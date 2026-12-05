#!/usr/bin/env python3
import argparse
import copy
import json
import mimetypes
import re
import shutil
import subprocess
import threading
import time
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

try:
    from syncplay_fixture import SyncPlayFixture
except ModuleNotFoundError:
    from Scripts.syncplay_fixture import SyncPlayFixture


TOKEN = "lightweaver-fixture-token"
USER_ID = "fixture-user"
DURATION = 45
SOURCE_NAMES = {"full": "Full Edition · 720p", "compact": "Compact Edition · 360p"}


def run_ffmpeg(directory, arguments):
    subprocess.run(
        [shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg", "-hide_banner", "-loglevel", "error", "-y"]
        + arguments,
        cwd=directory,
        check=True,
    )


def prepare_media(directory):
    directory.mkdir(parents=True, exist_ok=True)
    chapters = directory / "chapters.ffmetadata"
    chapters.write_text(";FFMETADATA1\n" + "".join(
        f"[CHAPTER]\nTIMEBASE=1/1000\nSTART={start * 1000}\nEND={end * 1000}\ntitle={title}\n"
        for start, end, title in [(0, 15, "Opening"), (15, 30, "Middle"), (30, DURATION, "Ending")]
    ), encoding="utf-8")
    subtitle = directory / "subtitle.srt"
    subtitle.write_text("\n".join(
        f"{index + 1}\n00:00:{start:02},000 --> 00:00:{min(start + 2, DURATION):02},000\nEnglish fixture subtitle\n"
        for index, start in enumerate(range(0, DURATION, 2))
    ), encoding="utf-8")
    subtitle_image = directory / "subtitle.ppm"
    glyphs = {
        "E": [31, 16, 16, 30, 16, 16, 31], "N": [17, 25, 25, 21, 19, 19, 17],
        "G": [14, 17, 16, 23, 17, 17, 14], "L": [16, 16, 16, 16, 16, 16, 31],
        "I": [31, 4, 4, 4, 4, 4, 31], "S": [15, 16, 16, 14, 1, 1, 30],
        "H": [17, 17, 17, 31, 17, 17, 17], "F": [31, 16, 16, 30, 16, 16, 16],
        "X": [17, 17, 10, 4, 10, 17, 17], "T": [31, 4, 4, 4, 4, 4, 4],
        "U": [17, 17, 17, 17, 17, 17, 14], "R": [30, 17, 17, 30, 20, 18, 17],
        " ": [0] * 7,
    }
    pixels = bytearray(400 * 42 * 3)
    for letter_index, letter in enumerate("ENGLISH FIXTURE"):
        for row, bits in enumerate(glyphs[letter]):
            for column in range(5):
                if bits & (1 << (4 - column)):
                    for dy in range(4):
                        for dx in range(4):
                            offset = ((row * 4 + dy + 7) * 400 + letter_index * 24 + column * 4 + dx + 20) * 3
                            pixels[offset:offset + 3] = b"\xff\xff\xff"
    subtitle_image.write_bytes(b"P6\n400 42\n255\n" + pixels)
    for source, size, pattern in [("full", "1280x720", "testsrc2"), ("compact", "640x360", "smptebars")]:
        destination = directory / f"{source}.mp4"
        if not destination.exists():
            run_ffmpeg(directory, [
                "-f", "lavfi", "-i", f"{pattern}=size={size}:rate=15",
                "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
                "-f", "lavfi", "-i", "sine=frequency=660:sample_rate=48000",
                "-t", str(DURATION), "-map", "0:v", "-map", "1:a", "-map", "2:a",
                "-c:v", "libx264", "-preset", "ultrafast", "-crf", "27", "-pix_fmt", "yuv420p",
                "-g", "30", "-c:a", "aac", "-b:a", "96k", "-metadata:s:a:0", "language=eng",
                "-metadata:s:a:1", "language=fra", "-movflags", "+faststart", str(destination),
            ])
        chapter_stamp = directory / f".{source}-chapters-v1"
        if not chapter_stamp.exists():
            staged = directory / f"{source}-chapters.mp4"
            run_ffmpeg(directory, [
                "-i", str(destination), "-i", str(chapters), "-map", "0", "-map_metadata", "0",
                "-map_chapters", "1", "-c", "copy", "-movflags", "+faststart", str(staged),
            ])
            staged.replace(destination)
            chapter_stamp.touch()
        burned = directory / f"{source}-sub.mp4"
        if not burned.exists():
            run_ffmpeg(directory, [
                "-i", str(destination), "-loop", "1", "-i", str(subtitle_image), "-filter_complex", "[0:v][1:v]overlay=(W-w)/2:H-h-20[v]", "-map", "[v]", "-map", "0:a", "-t", str(DURATION),
                "-c:v", "libx264", "-preset", "ultrafast", "-crf", "27", "-g", "30", "-c:a", "copy", str(burned),
            ])
        for subtitles in [False, True]:
            for audio in [1, 2, 3]:
                hls = directory / f"hls-{source}-{audio}-{int(subtitles)}"
                hls.mkdir(exist_ok=True)
                playlist = hls / "master.m3u8"
                if playlist.exists():
                    continue
                arguments = ["-i", str(burned if subtitles else destination)]
                if audio == 3:
                    arguments += ["-i", str(directory / "audio.m4a")]
                if audio == 3 and not (directory / "audio.m4a").exists():
                    run_ffmpeg(directory, ["-f", "lavfi", "-i", "sine=frequency=880:sample_rate=48000", "-t", str(DURATION), "-c:a", "aac", str(directory / "audio.m4a")])
                arguments += [
                    "-map", "0:v:0", "-map", "1:a:0" if audio == 3 else f"0:a:{audio - 1}",
                    "-c", "copy", "-hls_time", "2", "-hls_list_size", "0", "-hls_playlist_type", "vod",
                    "-hls_segment_filename", str(hls / "segment%03d.ts"), str(playlist),
                ]
                run_ffmpeg(directory, arguments)
        for image, width, height in [("poster", 300, 450), ("backdrop", 960, 540)]:
            destination = directory / f"{source}-{image}.jpg"
            if not destination.exists():
                run_ffmpeg(directory, ["-i", str(directory / f"{source}.mp4"), "-frames:v", "1", "-vf", f"scale={width}:{height}", str(destination)])
        trickplay = directory / f"{source}-trickplay.jpg"
        if not trickplay.exists():
            run_ffmpeg(directory, ["-i", str(directory / f"{source}.mp4"), "-vf", "fps=1/3,scale=320:180,tile=5x3", "-frames:v", "1", str(trickplay)])


def user_data(played=False, favorite=False, position=0):
    return {"Key": "fixture-user-data", "Played": played, "IsFavorite": favorite, "PlaybackPositionTicks": position, "PlayedPercentage": position / (DURATION * 100000)}


ALPHABET_SHELF = ["Aurora", "Beacon", "Cedar", "Driftwood", "Ember", "Fieldnotes", "Glass", "Harbor", "Iron", "Juniper", "Kestrel",
                  "Lantern", "Midnight", "Northbound", "Orbit", "Paper", "Ridge", "Salt", "Tide", "Undertow", "Velvet", "Westerly"]
SHELF_GENRES = ["Drama", "Comedy", "Thriller", "Romance"]
PERSON_ID = "person-ada"
PERSON_YEARS = [2025, 2024, 2023, 2022, 2021, 2019, 2018, 2016, 2015, 2013, 2011, 2009]
PERSON_CHARACTERS = ["Mara Quill", "Ines", "Captain Ross", "Dr. Vale", "Lena", "Older Mara", "Rosa", "The Widow", "Clara", "Herself", "Joana", "Marta"]
PERSON_BIO = ("Portuguese actor and filmmaker who began in regional theatre before her first screen role in 2001. Known for long "
              "collaborations with director Tomas Adler and for her own debut feature, which she also wrote. She splits her time "
              "between Lisbon and London, teaches a screen-acting workshop every summer, and has served on the juries of three "
              "European festivals. Her second feature as director, a quiet coastal drama shot over four winters, premiered in "
              "2024 to a long standing ovation and is still touring festivals.")


class Fixture:
    def __init__(self, directory, library_count, alphabet_library=False):
        self.directory = directory
        self.library_count = library_count
        self.alphabet_library = alphabet_library
        self.lock = threading.RLock()
        self.requests = deque(maxlen=1000)
        self.sessions = 0
        self.syncplay = SyncPlayFixture()
        self.reset()

    def reset(self):
        with self.lock:
            self.controls = {"mutationErrors": False, "negotiationErrors": False, "negotiationDelay": 0, "transcodeErrors": False, "pageDelay": 0, "pageCap": 0, "downloadDelay": 0.04, "quickConnectEnabled": True, "quickConnectState": "pending"}
            self.quick_connect_requests = {}
            self.quick_connect_sequence = 0
            self.items = {}
            for index in range(self.library_count):
                item_id = f"movie-{index:04d}"
                self.items[item_id] = {
                    "Id": item_id, "Name": f"Fixture Film {index:04d}", "SortName": f"Fixture Film {index:04d}",
                    "Type": "Movie", "ParentId": "movies", "RunTimeTicks": DURATION * 10000000,
                    "DateCreated": f"2026-09-{1 + index % 28:02d}T12:00:00Z", "ProductionYear": 2026,
                    "Overview": "Locally generated verification media with two named editions and selectable tracks.",
                    "Genres": ["Drama" if index % 2 == 0 else "Comedy"], "ImageTags": {"Primary": "fixture-v1"},
                    "BackdropImageTags": ["fixture-v1"], "UserData": user_data(favorite=index == 0, position=50000000 if index == 0 else 0),
                }
            if self.alphabet_library:
                titles = [f"{word} {number}" for word in ALPHABET_SHELF for number in range(1, 9)] + ["1984 Revisited", "9 Lives"]
                for index, title in enumerate(titles):
                    item_id = f"shelf-{index:03d}"
                    self.items[item_id] = dict(copy.deepcopy(self.items["movie-0000"]), Id=item_id, Name=title, SortName=title, ParentId="shelf",
                                               Genres=[SHELF_GENRES[index % 4]], UserData=user_data(played=index % 5 == 2))
            self.items["broken-direct"] = dict(copy.deepcopy(self.items["movie-0000"]), Id="broken-direct", Name="Recovery · Broken Direct Stream", UserData=user_data())
            self.items["series"] = {"Id": "series", "Name": "Fixture Series", "Type": "Series", "ParentId": "shows", "Overview": "Three ordered local episodes", "ImageTags": {"Primary": "fixture-v1"}, "UserData": user_data()}
            self.items["season"] = {"Id": "season", "Name": "Season 1", "Type": "Season", "SeriesId": "series", "IndexNumber": 1, "UserData": user_data()}
            for number in range(1, 4):
                self.items[f"episode-{number}"] = {
                    "Id": f"episode-{number}", "Name": f"Episode {number}", "Type": "Episode", "ParentId": "season",
                    "SeriesId": "series", "SeriesName": "Fixture Series", "SeasonId": "season", "SeasonName": "Season 1",
                    "IndexNumber": number, "ParentIndexNumber": 1, "RunTimeTicks": DURATION * 10000000,
                    "ImageTags": {"Primary": "fixture-v1"}, "UserData": user_data(played=number == 1, position=70000000 if number == 2 else 0),
                }
            self.add_people()

    def add_people(self):
        """Ada Moreno acts in the first twelve films, directs four (one she also acts in) and wrote the series."""
        self.items[PERSON_ID] = {
            "Id": PERSON_ID, "Name": "Ada Moreno", "Type": "Person", "Overview": PERSON_BIO,
            "PremiereDate": "1978-03-12T00:00:00Z", "ProductionLocations": ["Lisbon, Portugal"], "ImageTags": {"Primary": "fixture-v1"},
        }
        credit = {"Id": PERSON_ID, "Name": "Ada Moreno", "PrimaryImageTag": "fixture-v1"}
        acting = [(index, PERSON_CHARACTERS[index], year) for index, year in enumerate(PERSON_YEARS)]
        directing = [(1, None, None), (20, None, 2020), (21, None, 2017), (22, None, 2012)]
        for index, character, year in acting + directing:
            movie = self.items.get(f"movie-{index:04d}")
            if movie is None:
                continue
            role = dict(credit, Role=character, Type="Actor") if character else dict(credit, Role="Director", Type="Director")
            movie.setdefault("People", []).append(role)
            if year:
                movie["ProductionYear"] = year
        self.items["series"]["People"] = [dict(credit, Role="Writer", Type="Writer")]

    def source(self, name, item_id):
        width, height = (1280, 720) if name == "full" else (640, 360)
        return {
            "Id": name, "Name": SOURCE_NAMES[name], "Container": "mp4", "Protocol": "File", "Type": "Default",
            "Path": f"{name}.mp4", "RunTimeTicks": DURATION * 10000000,
            "Size": (self.directory / f"{name}.mp4").stat().st_size, "SupportsDirectPlay": True,
            "SupportsDirectStream": True, "SupportsTranscoding": True, "DefaultAudioStreamIndex": 1,
            "DefaultSubtitleStreamIndex": -1, "MediaStreams": [
                {"Index": 0, "Type": "Video", "Codec": "h264", "Width": width, "Height": height, "RealFrameRate": 15, "IsDefault": True, "VideoRangeType": "SDR"},
                {"Index": 1, "Type": "Audio", "Codec": "aac", "Language": "eng", "Channels": 1, "IsDefault": True, "DisplayTitle": "English · 440 Hz"},
                {"Index": 2, "Type": "Audio", "Codec": "aac", "Language": "fra", "Channels": 1, "DisplayTitle": "French · 660 Hz"},
                {"Index": 3, "Type": "Audio", "Codec": "aac", "Language": "deu", "Channels": 1, "IsExternal": True, "DeliveryUrl": "/fixture/audio.m4a", "DisplayTitle": "German sidecar · 880 Hz"},
                {"Index": 4, "Type": "Subtitle", "Codec": "subrip", "Language": "eng", "IsExternal": True, "DeliveryUrl": "/fixture/subtitle.srt", "DisplayTitle": "English fixture"},
            ],
        }

    def page(self, items, query):
        start = int(query.get("startindex", "0"))
        limit = int(query.get("limit", str(len(items))))
        cap = int(self.controls["pageCap"])
        if cap > 0:
            limit = min(limit, cap)
        return {"Items": copy.deepcopy(items[start:start + limit]), "TotalRecordCount": len(items), "StartIndex": start}

    def catalog(self, query):
        ids = query.get("ids")
        if ids:
            items = [copy.deepcopy(self.items[item_id]) for item_id in ids.split(",") if item_id in self.items]
            for item in items:
                item["Trickplay"] = {name: {"320": {"Width": 320, "Height": 180, "TileWidth": 5, "TileHeight": 3, "ThumbnailCount": 15, "Interval": 3000}} for name in SOURCE_NAMES}
            return items
        items = list(self.items.values())
        parent = query.get("parentid")
        if parent:
            items = [item for item in items if item.get("ParentId") == parent]
        else:
            items = [item for item in items if item["Type"] in ["Movie", "Series", "Episode"]]
        types = query.get("includeitemtypes")
        if types:
            items = [item for item in items if item["Type"].lower() in types.lower().split(",")]
        people = set(filter(None, query.get("personids", "").split(",")))
        if people:
            items = [item for item in items if people.intersection(entry["Id"] for entry in item.get("People", []))]
        term = query.get("searchterm", "").lower()
        prefix = query.get("namestartswith", "").lower()
        bound = query.get("namelessthan", "").lower()
        genres = set(filter(None, query.get("genres", "").replace("|", ",").split(",")))
        filters = query.get("filters", "").lower().split(",")
        items = [item for item in items if term in item["Name"].lower() and item["Name"].lower().startswith(prefix)]
        if bound:
            items = [item for item in items if item["Name"].lower() < bound]
        if genres:
            items = [item for item in items if genres.intersection(item.get("Genres", []))]
        for filter_name, key, expected in [("isplayed", "Played", True), ("isunplayed", "Played", False), ("isfavorite", "IsFavorite", True)]:
            if filter_name in filters:
                items = [item for item in items if item["UserData"][key] == expected]
        sort = query.get("sortby", "SortName").lower()
        sort_key = {"datecreated": "DateCreated", "premieredate": "DateCreated", "productionyear": "ProductionYear"}.get(sort, "Name")
        items.sort(key=lambda item: (item.get(sort_key, ""), item["Id"]), reverse=query.get("sortorder", "Ascending").lower() == "descending")
        return items


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_arguments):
        pass

    @property
    def fixture(self):
        return self.server.fixture

    def json_response(self, value, status=200):
        payload = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(payload)

    def empty_response(self):
        self.send_response(204)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        self.handle_request()

    def do_HEAD(self):
        self.handle_request()

    def do_POST(self):
        self.handle_request()

    def do_DELETE(self):
        self.handle_request()

    def handle_request(self):
        try:
            self.route()
        except (BrokenPipeError, ConnectionResetError):
            pass
        except (ValueError, KeyError, json.JSONDecodeError) as error:
            self.json_response({"Error": str(error)}, 400)

    def route(self):
        parts = urlsplit(self.path)
        path = parts.path
        query = {key.lower(): ",".join(values) for key, values in parse_qs(parts.query).items()}
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))) or b"{}")
        public = path in ["/Users/AuthenticateByName", "/Users/AuthenticateWithQuickConnect", "/System/Info/Public", "/QuickConnect/Enabled", "/QuickConnect/Initiate", "/QuickConnect/Connect"]
        if not public and TOKEN not in self.headers.get("Authorization", "") and query.get("apikey") != TOKEN and query.get("api_key") != TOKEN:
            self.json_response({"Error": "Fixture authorization required"}, 401)
            return
        safe_body = {key: value for key, value in body.items() if key.lower() not in ["password", "pw", "accesstoken", "token", "username", "secret"]}
        with self.fixture.lock:
            self.fixture.requests.append({"method": self.command, "path": path, "query": {key: value for key, value in query.items() if key not in ["apikey", "api_key", "token", "secret"]}, "body": safe_body, "time": time.monotonic()})
        if self.fixture.syncplay.handle(self, path, query, body):
            return
        if path == "/__requests":
            self.json_response(list(self.fixture.requests))
        elif path == "/__control":
            if self.command == "POST":
                if body.pop("reset", False):
                    self.fixture.reset()
                if body.pop("clearRequests", False):
                    self.fixture.requests.clear()
                self.fixture.controls.update({key: value for key, value in body.items() if key in self.fixture.controls})
            self.json_response(self.fixture.controls)
        elif path == "/Users/AuthenticateByName":
            if self.command != "POST" or body.get("Username", "").lower() != "fixture" or body.get("Pw") != "fixture":
                self.json_response({"Error": "Invalid credentials"}, 401)
            else:
                self.authentication_response()
        elif path == "/Users/AuthenticateWithQuickConnect":
            secret = body.get("Secret")
            if secret not in self.fixture.quick_connect_requests or self.fixture.controls["quickConnectState"] != "approved":
                self.json_response({"Error": "Quick Connect is not authorized"}, 401)
            else:
                self.authentication_response()
        elif path == "/Users/Me":
            self.json_response({"Id": USER_ID, "Name": "Fixture User"})
        elif path == "/System/Info/Public":
            self.json_response({"ServerName": "LightWeaver Fixture", "Id": "fixture-server", "Version": "10.11.11"})
        elif path == "/QuickConnect/Enabled":
            self.json_response(self.fixture.controls["quickConnectEnabled"])
        elif path == "/QuickConnect/Initiate":
            if not self.fixture.controls["quickConnectEnabled"]:
                self.json_response({"Error": "Quick Connect is disabled"}, 401)
            else:
                with self.fixture.lock:
                    self.fixture.quick_connect_sequence += 1
                    sequence = self.fixture.quick_connect_sequence
                    secret = f"fixture-quick-connect-{sequence}"
                    self.fixture.quick_connect_requests[secret] = f"{sequence:06d}"
                self.quick_connect_response(secret)
        elif path == "/QuickConnect/Connect":
            secret = query.get("secret")
            if secret not in self.fixture.quick_connect_requests or self.fixture.controls["quickConnectState"] == "expired":
                self.json_response({"Error": "Quick Connect request expired"}, 404)
            else:
                self.quick_connect_response(secret)
        elif path == "/UserViews":
            views = [{"Id": "movies", "Name": "Movies", "Type": "CollectionFolder", "CollectionType": "movies"}, {"Id": "shows", "Name": "Series", "Type": "CollectionFolder", "CollectionType": "tvshows"}]
            if self.fixture.alphabet_library:
                views.append({"Id": "shelf", "Name": "Alphabet Shelf", "Type": "CollectionFolder", "CollectionType": "movies"})
            self.json_response(self.fixture.page(views, query))
        elif path == "/Items":
            if int(query.get("startindex", "0")) > 0:
                time.sleep(float(self.fixture.controls["pageDelay"]))
            self.json_response(self.fixture.page(self.fixture.catalog(query), query))
        elif path == "/Items/Latest":
            self.json_response(self.fixture.catalog(dict(query, sortby="DateCreated", sortorder="Descending"))[:int(query.get("limit", "16"))])
        elif path == "/UserItems/Resume":
            self.json_response(self.fixture.page([item for item in self.fixture.catalog(query) if item["UserData"]["PlaybackPositionTicks"] > 0 and not item["UserData"]["Played"]], query))
        elif path == "/Shows/NextUp":
            episodes = [self.fixture.items[f"episode-{number}"] for number in range(1, 4) if not self.fixture.items[f"episode-{number}"]["UserData"]["Played"]]
            self.json_response(self.fixture.page(episodes[:1], query))
        elif path == "/Shows/series/Seasons":
            self.json_response(self.fixture.page([self.fixture.items["season"]], query))
        elif path == "/Shows/series/Episodes":
            self.json_response(self.fixture.page([self.fixture.items[f"episode-{number}"] for number in range(1, 4)], query))
        elif path == "/Genres":
            names = sorted({genre for item in self.fixture.catalog({"parentid": query.get("parentid", "")}) for genre in item.get("Genres", [])})
            self.json_response(self.fixture.page([{"Id": name.lower(), "Name": name} for name in names], query))
        elif path == "/Persons" or path.endswith("/Similar"):
            self.json_response(self.fixture.page([], query))
        elif match := re.fullmatch(r"/Items/([^/]+)/PlaybackInfo", path):
            self.playback_info(match[1], body)
        elif match := re.fullmatch(r"/Items/([^/]+)", path):
            self.json_response(self.fixture.items[match[1]])
        elif match := re.fullmatch(r"/User(Played|Favorite)Items/([^/]+)", path):
            if self.fixture.controls["mutationErrors"]:
                self.json_response({"Error": "Deliberate mutation failure"}, 500)
            else:
                data = self.fixture.items[match[2]]["UserData"]
                data["Played" if match[1] == "Played" else "IsFavorite"] = self.command == "POST"
                self.json_response(data)
        elif path.startswith("/Sessions/Playing"):
            item = self.fixture.items.get(body.get("ItemId"))
            if item and "PositionTicks" in body:
                item["UserData"]["PlaybackPositionTicks"] = body["PositionTicks"]
                if body["PositionTicks"] >= (DURATION - 2) * 10000000:
                    item["UserData"]["Played"] = True
            self.empty_response()
        elif path.startswith("/MediaSegments/"):
            self.json_response({"Items": []})
        elif path.endswith("/IntroSkipperSegments"):
            self.json_response({}, 404)
        elif match := re.fullmatch(r"/Items/([^/]+)/Images/(Primary|Backdrop)(?:/0)?", path):
            self.serve_file(self.fixture.directory / f"full-{'poster' if match[2] == 'Primary' else 'backdrop'}.jpg", image=True)
        elif match := re.fullmatch(r"/Videos/([^/]+)/Trickplay/320/0.jpg", path):
            source = query.get("mediasourceid", "full")
            self.serve_file(self.fixture.directory / f"{source}-trickplay.jpg", image=True)
        elif match := re.fullmatch(r"/Videos/([^/]+)/stream(?:\.mp4)?", path):
            if match[1] == "broken-direct":
                self.json_response({"Error": "Deliberate direct playback failure"}, 503)
            else:
                source = query.get("mediasourceid", "full")
                slow = "mpv" not in self.headers.get("User-Agent", "").lower() and self.command != "HEAD"
                self.serve_file(self.fixture.directory / f"{source}.mp4", slow=slow)
        elif path.startswith("/fixture/"):
            relative = Path(path.removeprefix("/fixture/"))
            if ".." in relative.parts:
                self.json_response({}, 404)
            elif relative.parts[0].startswith("hls-") and self.fixture.controls["transcodeErrors"]:
                self.json_response({"Error": "Deliberate transcode failure"}, 503)
            else:
                self.serve_file(self.fixture.directory / relative)
        else:
            self.json_response({"Error": "Unsupported fixture route", "Path": path}, 404)

    def authentication_response(self):
        self.json_response({"AccessToken": TOKEN, "User": {"Id": USER_ID, "Name": "Fixture User"}, "ServerId": "fixture-server"})

    def quick_connect_response(self, secret):
        self.json_response({"Code": self.fixture.quick_connect_requests[secret], "Secret": secret, "Authenticated": self.fixture.controls["quickConnectState"] == "approved"})

    def playback_info(self, item_id, body):
        time.sleep(max(0, min(10, float(self.fixture.controls["negotiationDelay"]))))
        if self.fixture.controls["negotiationErrors"]:
            self.json_response({"Error": "Deliberate negotiation failure"}, 500)
            return
        source_name = body.get("MediaSourceId", "full") or "full"
        if source_name not in SOURCE_NAMES:
            self.json_response({"Error": "Unknown fixture media source"}, 400)
            return
        names = [source_name] + [name for name in SOURCE_NAMES if name != source_name]
        sources = [self.fixture.source(name, item_id) for name in names]
        if body.get("EnableDirectPlay") is False:
            audio = body.get("AudioStreamIndex", 1)
            audio = audio if audio in [1, 2, 3] else 1
            subtitle = body.get("SubtitleStreamIndex", -1)
            sources = sources[:1]
            sources[0].update(SupportsDirectPlay=False, SupportsDirectStream=False, TranscodingUrl=f"/fixture/hls-{source_name}-{audio}-{int(subtitle is not None and subtitle >= 0)}/master.m3u8", TranscodingContainer="ts", TranscodingSubProtocol="hls")
        self.fixture.sessions += 1
        self.json_response({"PlaySessionId": f"fixture-session-{self.fixture.sessions}", "MediaSources": sources})

    def serve_file(self, file_path, image=False, slow=False):
        if not file_path.is_file():
            self.json_response({}, 404)
            return
        size = file_path.stat().st_size
        start, end = 0, size - 1
        range_value = self.headers.get("Range")
        status = 200
        if range_value:
            match = re.fullmatch(r"bytes=(\d*)-(\d*)", range_value)
            if not match or not any(match.groups()):
                self.range_failure(size)
                return
            if match[1]:
                start = int(match[1])
                end = min(int(match[2]), end) if match[2] else end
            else:
                length = int(match[2])
                start = max(0, size - length)
            if start >= size or start > end or (not match[1] and int(match[2]) == 0):
                self.range_failure(size)
                return
            status = 206
        self.send_response(status)
        self.send_header("Content-Type", "application/vnd.apple.mpegurl" if file_path.suffix == ".m3u8" else mimetypes.guess_type(file_path.name)[0] or "application/octet-stream")
        self.send_header("Content-Length", str(end - start + 1))
        self.send_header("Accept-Ranges", "bytes")
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        if not image:
            self.send_header("ETag", f'"{file_path.name}-{size}-{file_path.stat().st_mtime_ns}"')
        if image:
            self.send_header("Cache-Control", "private, max-age=3600")
            self.send_header("ETag", '"fixture-v1"')
        self.end_headers()
        if self.command == "HEAD":
            return
        with file_path.open("rb") as media:
            media.seek(start)
            remaining = end - start + 1
            while remaining:
                chunk = media.read(min(65536, remaining))
                self.wfile.write(chunk)
                self.wfile.flush()
                remaining -= len(chunk)
                if slow:
                    time.sleep(float(self.fixture.controls["downloadDelay"]))

    def range_failure(self, size):
        self.send_response(416)
        self.send_header("Content-Range", f"bytes */{size}")
        self.send_header("Content-Length", "0")
        self.end_headers()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=18976)
    parser.add_argument("--directory", type=Path, default=Path("/tmp/lightweaver-client-verification"))
    parser.add_argument("--library-count", type=int, default=450)
    parser.add_argument("--alphabet-library", action="store_true", help="add a library whose titles span the alphabet, with gaps")
    arguments = parser.parse_args()
    if arguments.library_count < 1:
        parser.error("--library-count must be positive")
    directory = arguments.directory.resolve()
    prepare_media(directory)
    server = ThreadingHTTPServer(("127.0.0.1", arguments.port), Handler)
    server.fixture = Fixture(directory, arguments.library_count, arguments.alphabet_library)
    print(f"Jellyfin fixture ready at http://127.0.0.1:{server.server_port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
