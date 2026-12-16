import importlib.machinery
import importlib.util
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


source = Path(__file__).resolve().parents[1] / "private_dot_local/libexec/aerospace/executable_workspace-session"
loader = importlib.machinery.SourceFileLoader("workspace_session", str(source))
spec = importlib.util.spec_from_loader(loader.name, loader)
session = importlib.util.module_from_spec(spec)
loader.exec_module(session)


class AeroSpaceSessionTests(unittest.TestCase):
    def test_matches_reopened_code_projects_by_title(self):
        saved = [
            session.Window(11, 100, "com.microsoft.VSCode", "old.py — alpha", "2"),
            session.Window(12, 100, "com.microsoft.VSCode", "README — beta", "3"),
        ]
        current = [
            session.Window(81, 200, "com.microsoft.VSCode", "README — beta", "1"),
            session.Window(82, 200, "com.microsoft.VSCode", "old.py — alpha", "1"),
        ]
        self.assertEqual(session.restore_plan(saved, current), [(81, "3"), (82, "2")])

    def test_login_can_collect_all_windows_on_workspace_ten(self):
        saved = [
            session.Window(11, 100, "terminal", "Shell", "1"),
            session.Window(12, 101, "editor", "Project", "2"),
            session.Window(13, 102, "chat", "Channel", "10"),
        ]
        current = [
            session.Window(81, 200, "terminal", "Shell", "10"),
            session.Window(82, 201, "editor", "Project", "10"),
            session.Window(83, 202, "chat", "Channel", "10"),
            session.Window(84, 203, "music", "Player", "10"),
        ]
        self.assertEqual(session.restore_plan(saved, current), [(81, "1"), (82, "2")])

    def test_profile_suffix_does_not_match_unrelated_code_projects(self):
        saved = [session.Window(11, 100, "com.microsoft.VSCode", "alpha — Work Profile", "2")]
        current = [session.Window(81, 200, "com.microsoft.VSCode", "beta — Work Profile", "1")]
        self.assertEqual(session.restore_plan(saved, current), [])

    def test_preserves_existing_placement_and_ignores_unrelated_windows(self):
        saved = [
            session.Window(11, 100, "browser", "Inbox", "2"),
            session.Window(12, 100, "mail", "Mail", "4"),
        ]
        current = [
            session.Window(81, 200, "browser", "New private window", "1"),
            session.Window(12, 100, "mail", "Mail with a new title", "5"),
        ]
        self.assertEqual(session.restore_plan(saved, current), [])
        current[1] = session.Window(12, 100, "mail", "Mail with a new title", "1")
        self.assertEqual(session.restore_plan(saved, current), [(12, "4")])

    def test_waits_for_startup_before_considering_duplicate_titles(self):
        saved = [session.Window(11, 100, "browser", "Inbox", "2")]
        current = [
            session.Window(81, 200, "browser", "Inbox", "1"),
            session.Window(82, 200, "browser", "Inbox", "1"),
        ]
        lock = io.StringIO()
        calls = []

        def sample():
            calls.append("sample")
            return current

        def wait(_):
            calls.append("wait")
            if len(calls) == 3:
                raise StopIteration

        with patch.object(session, "read_snapshot", return_value=saved), \
             patch.object(session, "read_windows", side_effect=sample), \
             patch.object(session, "aerospace") as command, \
             patch.object(session.time, "monotonic", side_effect=[0, 27, 30]), \
             patch.object(session.time, "sleep", side_effect=wait):
            with self.assertRaises(StopIteration):
                session.snapshot_loop(Path("unused"), startup_lock=lock, server="server", alive=lambda: True)
            command.assert_not_called()
        self.assertEqual(calls, ["wait", "sample", "wait"])
        self.assertEqual(lock.getvalue(), "server")

    def test_unlock_restores_surviving_windows_once_as_they_reappear(self):
        saved = [session.Window(i, 100, "browser", "same title", str(i)) for i in (2, 3, 4)]
        moved = session.Window(2, 100, "browser", "new tab title", "1")
        late = session.Window(3, 100, "browser", "", "1")
        placed = session.Window(4, 100, "browser", "", "7")
        unrelated = session.Window(9, 200, "browser", "same title", "1")
        with patch.object(session, "read_snapshot", return_value=saved), \
             patch.object(session, "read_windows", side_effect=[[], [moved, placed, unrelated],
                                                              [moved, late], StopIteration]), \
             patch.object(session.time, "sleep"), patch.object(session, "write_snapshot") as write, \
             patch.object(session, "aerospace") as command:
            with self.assertRaises(StopIteration):
                session.snapshot_loop(Path("unused"), startup_lock=io.StringIO("server"), server="server",
                                      alive=lambda: True, resume=True)
        self.assertEqual([call.args for call in command.call_args_list], [
            ("move-node-to-workspace", "--window-id", "2", "--", "2"),
            ("move-node-to-workspace", "--window-id", "3", "--", "3"),
        ])
        write.assert_not_called()

    def test_invalid_snapshot_shapes_are_ignored(self):
        valid = session.Window(11, 100, "mail", "Mail", "2").to_row()
        invalid = [
            None, {"version": 1}, [None], [{}],
            [dict(valid, workspace=2)], [dict(valid, **{"window-id": True})], [valid, valid],
        ]
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / "workspaces.json"
            for value in invalid:
                with self.subTest(value=value):
                    path.write_text(session.json.dumps(value))
                    self.assertIsNone(session.read_snapshot(path))

    def test_same_server_clears_snapshot_when_all_windows_close(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / "workspaces.json"
            saved = [session.Window(11, 100, "mail", "Mail", "2")]
            session.write_snapshot(path, saved)
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(session.read_snapshot(path), saved)
            with patch.object(session, "read_windows", return_value=[]), \
                 patch.object(session.time, "sleep", side_effect=StopIteration) as sleep, \
                 patch.object(session, "restore") as restore:
                with self.assertRaises(StopIteration):
                    session.snapshot_loop(path, startup_lock=io.StringIO("server"), server="server", alive=lambda: True)
                sleep.assert_called_once_with(session.POLL_SECONDS)
                restore.assert_not_called()
            self.assertEqual(path.read_text(), "[]")

    def test_failed_aerospace_query_keeps_snapshot(self):
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / "workspaces.json"
            saved = [session.Window(11, 100, "mail", "Mail", "2")]
            session.write_snapshot(path, saved)
            with patch.object(session, "read_windows", side_effect=ValueError), \
                 patch.object(session.time, "sleep", side_effect=StopIteration):
                with self.assertRaises(StopIteration):
                    session.snapshot_loop(path, startup_lock=io.StringIO("server"), server="server", alive=lambda: True)
            self.assertEqual(session.read_snapshot(path), saved)

    def test_owner_exit_during_query_prevents_write(self):
        with patch.object(session, "read_windows", return_value=[]), \
             patch.object(session, "write_snapshot") as write:
            alive = iter([True, False])
            session.snapshot_loop(Path("unused"), startup_lock=io.StringIO("server"),
                                  server="server", alive=lambda: next(alive))
            write.assert_not_called()

    def test_owner_exit_stops_remaining_workspace_moves(self):
        alive = iter([True, False])
        with patch.object(session, "aerospace") as command:
            session.restore([(81, "2"), (82, "3")], alive=lambda: next(alive))
            command.assert_called_once_with("move-node-to-workspace", "--window-id", "81", "--", "2")

    def test_orphan_exits_without_signaling_aerospace(self):
        with patch.object(session.os, "getppid", return_value=1), patch.object(session.os, "kill") as kill:
            self.assertFalse(session.owner_alive(10, 20))
            kill.assert_not_called()


if __name__ == "__main__":
    unittest.main()
