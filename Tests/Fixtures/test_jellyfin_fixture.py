import importlib.util
import json
import tempfile
import threading
import time
import unittest
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen


module_path = Path(__file__).resolve().parents[2] / "Scripts" / "jellyfin-fixture.py"
spec = importlib.util.spec_from_file_location("jellyfin_fixture", module_path)
fixture_module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture_module)


class JellyfinFixtureTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.directory = Path(self.temporary.name)
        (self.directory / "full.mp4").write_bytes(bytes(range(256)) * 4)
        (self.directory / "compact.mp4").write_bytes(b"compact edition")
        (self.directory / "full-poster.jpg").write_bytes(b"fixture image")
        self.server = fixture_module.ThreadingHTTPServer(("127.0.0.1", 0), fixture_module.Handler)
        self.server.fixture = fixture_module.Fixture(self.directory, 450)
        self.server.fixture.controls["downloadDelay"] = 0
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.base = f"http://127.0.0.1:{self.server.server_port}"

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.temporary.cleanup()

    def request(self, path, method="GET", body=None, authorize=True, headers=None):
        request_headers = dict(headers or {})
        if authorize:
            request_headers["Authorization"] = f'MediaBrowser Token="{fixture_module.TOKEN}"'
        payload = json.dumps(body).encode() if body is not None else None
        request = Request(self.base + path, data=payload, method=method, headers=request_headers)
        with urlopen(request, timeout=3) as response:
            return response.status, dict(response.headers), response.read()

    def json(self, path, **arguments):
        return json.loads(self.request(path, **arguments)[2])

    def test_login_is_public_and_media_requires_authorization(self):
        response = self.json("/Users/AuthenticateByName", method="POST", body={"Username": "Fixture", "Pw": "fixture"}, authorize=False)
        self.assertEqual(response["AccessToken"], fixture_module.TOKEN)
        with self.assertRaises(HTTPError) as error:
            self.request("/Items", authorize=False)
        self.assertEqual(error.exception.code, 401)
        with self.assertRaises(HTTPError) as error:
            self.request("/Items/movie-0000/Images/Primary", authorize=False)
        self.assertEqual(error.exception.code, 401)

    def test_password_login_rejects_wrong_password_and_unknown_user(self):
        for username, password in [("fixture", "wrong"), ("other", "fixture")]:
            with self.assertRaises(HTTPError) as error:
                self.request("/Users/AuthenticateByName", method="POST", body={"Username": username, "Pw": password}, authorize=False)
            self.assertEqual(error.exception.code, 401)

    def test_person_page_has_details_and_credits_in_several_roles(self):
        person = self.json("/Items/person-ada")
        self.assertEqual((person["Type"], person["Name"]), ("Person", "Ada Moreno"))
        self.assertEqual(person["ProductionLocations"], ["Lisbon, Portugal"])
        self.assertTrue(person["PremiereDate"].startswith("1978-03-12"))
        credits = self.json("/Items?personIds=person-ada&isRecursive=true&includeItemTypes=Movie,Series")["Items"]
        roles = {(item["Id"], entry["Type"], entry["Role"]) for item in credits for entry in item["People"] if entry["Id"] == "person-ada"}
        self.assertEqual(len(credits), 16)
        self.assertIn(("movie-0000", "Actor", "Mara Quill"), roles)
        self.assertTrue({("movie-0001", "Actor", "Ines"), ("movie-0001", "Director", "Director")} <= roles)
        self.assertIn(("series", "Writer", "Writer"), roles)
        self.assertNotIn("movie-0030", {item["Id"] for item in credits})

    def test_resume_accepts_repeated_item_type_query_parameters(self):
        result = self.json("/UserItems/Resume?includeItemTypes=Movie&includeItemTypes=Episode")
        self.assertEqual({item["Id"] for item in result["Items"]}, {"movie-0000", "episode-2"})

    def test_quick_connect_waits_for_approval_then_authenticates(self):
        self.assertTrue(self.json("/QuickConnect/Enabled", authorize=False))
        initiated = self.json("/QuickConnect/Initiate", method="POST", authorize=False)
        secret = initiated["Secret"]
        self.assertEqual(initiated["Code"], "000001")
        self.assertFalse(self.json(f"/QuickConnect/Connect?secret={secret}", authorize=False)["Authenticated"])
        with self.assertRaises(HTTPError) as error:
            self.request("/Users/AuthenticateWithQuickConnect", method="POST", body={"Secret": secret}, authorize=False)
        self.assertEqual(error.exception.code, 401)
        self.json("/__control", method="POST", body={"quickConnectState": "approved"})
        self.assertTrue(self.json(f"/QuickConnect/Connect?secret={secret}", authorize=False)["Authenticated"])
        credentials = self.json("/Users/AuthenticateWithQuickConnect", method="POST", body={"Secret": secret}, authorize=False)
        self.assertEqual(credentials["AccessToken"], fixture_module.TOKEN)
        journal = self.json("/__requests")
        self.assertFalse(any("secret" in request["query"] or "Secret" in request["body"] for request in journal))

    def test_quick_connect_expiration_disabled_and_unknown_secret(self):
        initiated = self.json("/QuickConnect/Initiate", method="POST", authorize=False)
        self.json("/__control", method="POST", body={"quickConnectState": "expired"})
        for secret in [initiated["Secret"], "unknown"]:
            with self.assertRaises(HTTPError) as error:
                self.request(f"/QuickConnect/Connect?secret={secret}", authorize=False)
            self.assertEqual(error.exception.code, 404)
        self.json("/__control", method="POST", body={"quickConnectEnabled": False})
        self.assertFalse(self.json("/QuickConnect/Enabled", authorize=False))
        with self.assertRaises(HTTPError) as error:
            self.request("/QuickConnect/Initiate", method="POST", authorize=False)
        self.assertEqual(error.exception.code, 401)

    def test_pages_are_bounded_and_filters_read_mutated_state(self):
        first = self.json("/Items?parentId=movies&limit=200&startIndex=0")
        second = self.json("/Items?parentId=movies&limit=200&startIndex=200")
        third = self.json("/Items?parentId=movies&limit=200&startIndex=400")
        self.assertEqual([len(page["Items"]) for page in [first, second, third]], [200, 200, 51])
        self.assertEqual(first["TotalRecordCount"], 451)
        self.assertTrue(all(isinstance(item["UserData"]["Key"], str) for item in first["Items"]))
        self.json("/UserPlayedItems/movie-0002", method="POST")
        watched = self.json("/Items?parentId=movies&filters=IsPlayed")
        self.assertEqual([item["Id"] for item in watched["Items"]], ["movie-0002"])
        self.json("/UserFavoriteItems/movie-0002", method="POST")
        self.assertTrue(self.json("/Items/movie-0002")["UserData"]["IsFavorite"])
        self.json("/UserFavoriteItems/movie-0002", method="DELETE")
        self.assertFalse(self.json("/Items/movie-0002")["UserData"]["IsFavorite"])
        drama = self.json("/Items?parentId=movies&genres=Drama&nameStartsWith=Fixture")
        self.assertTrue(all("Drama" in item["Genres"] for item in drama["Items"]))

    def test_genres_match_any_requested_genre_and_list_per_library(self):
        both = self.json("/Items?parentId=movies&genres=Drama&genres=Comedy&limit=1")
        drama = self.json("/Items?parentId=movies&genres=Drama&limit=1")
        self.assertEqual(both["TotalRecordCount"], 451)
        self.assertLess(drama["TotalRecordCount"], 451)
        names = [genre["Name"] for genre in self.json("/Genres?parentId=movies")["Items"]]
        self.assertEqual(names, ["Comedy", "Drama"])

    def test_alphabet_library_spans_letters_with_gaps(self):
        self.server.fixture = fixture_module.Fixture(self.directory, 450, alphabet_library=True)
        views = [view["Id"] for view in self.json("/UserViews")["Items"]]
        self.assertEqual(views, ["movies", "shows", "shelf"])
        shelf = self.json("/Items?parentId=shelf&limit=1")
        self.assertEqual(shelf["TotalRecordCount"], 178)
        self.assertEqual(self.json("/Items?parentId=shelf&nameStartsWith=M&limit=1")["TotalRecordCount"], 8)
        self.assertEqual(self.json("/Items?parentId=shelf&nameStartsWith=Q&limit=1")["TotalRecordCount"], 0)
        self.assertEqual(self.json("/Items?parentId=shelf&nameLessThan=A&limit=1")["TotalRecordCount"], 2)
        names = [genre["Name"] for genre in self.json("/Genres?parentId=shelf")["Items"]]
        self.assertEqual(names, ["Comedy", "Drama", "Romance", "Thriller"])

    def test_server_page_cap_preserves_total_and_raw_next_offset(self):
        controls = self.json("/__control", method="POST", body={"pageCap": 50})
        self.assertEqual(controls["pageCap"], 50)
        first = self.json("/Items?parentId=movies&limit=200&startIndex=0")
        second = self.json("/Items?parentId=movies&limit=200&startIndex=50")
        self.assertEqual(len(first["Items"]), 50)
        self.assertEqual(len(second["Items"]), 50)
        self.assertEqual(first["TotalRecordCount"], 451)
        self.assertEqual(second["TotalRecordCount"], 451)
        self.assertEqual(second["StartIndex"], 50)
        self.assertTrue(set(item["Id"] for item in first["Items"]).isdisjoint(
            item["Id"] for item in second["Items"]
        ))
        self.json("/__control", method="POST", body={"pageCap": 0})
        self.assertEqual(len(self.json("/Items?parentId=movies&limit=200")["Items"]), 200)

    def test_source_and_transcode_tracks_follow_negotiation(self):
        result = self.json("/Items/movie-0000/PlaybackInfo", method="POST", body={"MediaSourceId": "compact", "EnableDirectPlay": True})
        self.assertEqual(result["MediaSources"][0]["Id"], "compact")
        result = self.json("/Items/broken-direct/PlaybackInfo", method="POST", body={"MediaSourceId": "compact", "EnableDirectPlay": False, "AudioStreamIndex": 3, "SubtitleStreamIndex": 4})
        source = result["MediaSources"][0]
        self.assertFalse(source["SupportsDirectPlay"])
        self.assertEqual(source["TranscodingUrl"], "/fixture/hls-compact-3-1/master.m3u8")
        with self.assertRaises(HTTPError) as error:
            self.request("/Videos/broken-direct/stream?static=true")
        self.assertEqual(error.exception.code, 503)

    def test_pending_negotiation_is_journaled_before_delayed_response(self):
        self.json("/__control", method="POST", body={"negotiationDelay": 0.3})
        result = []
        pending = threading.Thread(target=lambda: result.append(self.json(
            "/Items/movie-0000/PlaybackInfo", method="POST", body={"AudioStreamIndex": 2}
        )))
        pending.start()
        deadline = time.monotonic() + 1
        journal = []
        while time.monotonic() < deadline:
            journal = self.json("/__requests")
            if any(request["path"].endswith("/PlaybackInfo") for request in journal):
                break
            time.sleep(0.01)
        self.assertTrue(any(request["path"].endswith("/PlaybackInfo") for request in journal))
        self.assertEqual(result, [])
        pending.join(timeout=2)
        self.assertFalse(pending.is_alive())
        self.assertIn("PlaySessionId", result[0])

    def test_ranges_and_head_support_download_resume(self):
        status, headers, body = self.request("/Videos/movie-0000/stream", headers={"Range": "bytes=10-19"})
        self.assertEqual(status, 206)
        self.assertEqual(headers["Content-Range"], "bytes 10-19/1024")
        self.assertEqual(body, bytes(range(10, 20)))
        self.assertEqual(self.request("/Videos/movie-0000/stream", headers={"Range": "bytes=-3"})[2], bytes([253, 254, 255]))
        status, headers, body = self.request("/Videos/movie-0000/stream", method="HEAD")
        self.assertEqual(status, 200)
        self.assertEqual(headers["Content-Length"], "1024")
        self.assertEqual(body, b"")
        with self.assertRaises(HTTPError) as error:
            self.request("/Videos/movie-0000/stream", headers={"Range": "bytes=1024-"})
        self.assertEqual(error.exception.code, 416)
        self.assertEqual(error.exception.headers["Content-Range"], "bytes */1024")
        self.assertEqual(self.request("/Videos/movie-0000/stream?mediaSourceId=compact")[2], b"compact edition")

    def test_controls_errors_queue_and_sanitized_requests(self):
        self.json("/__control", method="POST", body={"mutationErrors": True})
        with self.assertRaises(HTTPError) as error:
            self.request("/UserPlayedItems/movie-0000", method="POST")
        self.assertEqual(error.exception.code, 500)
        self.json("/__control", method="POST", body={"reset": True})
        self.assertEqual(self.json("/Shows/NextUp")["Items"][0]["Id"], "episode-2")
        episodes = self.json("/Shows/series/Episodes")
        self.assertEqual([item["Id"] for item in episodes["Items"]], ["episode-1", "episode-2", "episode-3"])
        self.request("/Users/AuthenticateByName", method="POST", body={"Username": "Fixture", "Pw": "fixture"}, authorize=False)
        logged = self.json("/__requests")
        self.assertFalse(any("Pw" in request["body"] or "Username" in request["body"] for request in logged))
        self.request("/Sessions/Playing/Stopped", method="POST", body={"ItemId": "episode-2", "PositionTicks": 440000000})
        self.assertTrue(self.json("/Items/episode-2")["UserData"]["Played"])
        trickplay = self.json("/Items?ids=movie-0000&fields=Trickplay")["Items"][0]["Trickplay"]
        self.assertEqual(set(trickplay), {"full", "compact"})


if __name__ == "__main__":
    unittest.main()
