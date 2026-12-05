import json
import unittest

import test_announcer as harness


class DiagnosticsTest(unittest.TestCase):
    # Reuse the actual-Lua integration harness, not its unrelated test cases.
    setUp = harness.AnnouncerTest.setUp
    start_runtime = harness.AnnouncerTest.start_runtime
    run_lua = harness.AnnouncerTest.run_lua
    saved_state = harness.AnnouncerTest.saved_state

    def report(self, text="Unexpected double on first credit"):
        self.run_lua('SlashCmdList.FOREVERPVPANNOUNCER("report")')
        self.lua.globals().issue = text
        self.run_lua("""
            local window = mock.find("Frame", "Capture tester report")
            for _, f in ipairs(mock.frames) do
                if f.kind == "EditBox" and f.parent.parent == window then f:SetText(issue) end
            end
            mock.find("Button", "Save report"):Click()
        """)

    def reports(self):
        export = self.lua.globals().addon.ExportDiagnostics()
        return [json.loads(line) for line in export.splitlines()[5:]]

    def test_command_freezes_before_description_and_repeated_command_preserves_pending(self):
        self.run_lua("""
            addon.db.options.credit, addon.db.options.interval = "shared", 5
            mock.event("PLAYER_ENTERING_WORLD", false, true)
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            SlashCmdList.FOREVERPVPANNOUNCER("report")
            mock.advance(1)
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            addon.db.options.interval = 10
            SlashCmdList.FOREVERPVPANNOUNCER("report")
        """)
        self.report()
        capture = self.reports()[0]["capture"]
        self.assertEqual(capture["state"]["chain"], 1)
        self.assertEqual(capture["settings"]["interval"], 5)
        self.assertEqual(capture["stats"]["sharedEvents"], 1)
        self.assertEqual(self.lua.globals().addon.db.session.chain, 2)

    def test_saved_reports_survive_runtime_restart_without_changing_settings(self):
        self.run_lua('addon.db.options.interval = 5; addon.AssignSound("whos-next.mp3", "kill2")')
        self.report('Unicode café\n"quoted" \\ text')
        before = self.saved_state()
        expected = self.lua.globals().addon.ExportDiagnostics()
        self.start_runtime(before)
        self.assertEqual(self.lua.globals().addon.ExportDiagnostics(), expected)
        self.assertEqual(self.saved_state()["options"], before["options"])
        self.assertEqual(self.reports()[0]["description"], 'Unicode café\n"quoted" \\ text')

    def test_cancel_close_and_escape_do_not_save(self):
        for action in ('mock.find("Button", "Cancel"):Click()',
                       'mock.find("Frame", "Capture tester report"):Hide()',
                       '''for _, f in ipairs(mock.frames) do
                           if f.kind == "EditBox" and f.parent.parent == mock.find("Frame", "Capture tester report")
                           then f.scripts.OnEscapePressed(f) end end'''):
            self.run_lua('SlashCmdList.FOREVERPVPANNOUNCER("report"); ' + action)
            self.assertEqual(self.reports(), [])
        self.report()
        self.assertEqual(len(self.reports()), 1)

    def test_retention_and_history_are_bounded_oldest_evicted(self):
        self.run_lua("""
            addon.db.options.credit = "shared"
            for i = 1, 200 do mock.event("PLAYER_PVP_KILLS_CHANGED", "player") end
        """)
        for number in range(23):
            self.report(str(number))
        reports = self.reports()
        self.assertEqual(len(reports), 20)
        self.assertEqual([r["description"] for r in reports], [str(i) for i in range(3, 23)])
        self.assertEqual(len(reports[-1]["capture"]["history"]), 80)
        self.assertGreater(reports[-1]["capture"]["eventsSeen"], 80)
        self.start_runtime(self.saved_state())
        self.assertEqual(len(self.reports()), 20)

    def test_export_replays_five_second_first_credit_decisions_without_identities(self):
        self.run_lua("""
            addon.db.options.credit, addon.db.options.interval = "shared", 5
            mock.event("PLAYER_ENTERING_WORLD", false, true)
            mock.event("PARTY_KILL", "Player-Me", "Player-private-name")
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            mock.advance(4.9)
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            mock.event("CHAT_MSG_SYSTEM", "private arbitrary chat")
        """)
        self.report()
        capture = self.reports()[0]["capture"]
        events = [v for _, v in sorted(capture["history"].items())]
        inputs = [v for v in events if v["event"] == "kill-input"]
        self.assertEqual([v["chain"] for v in inputs], [0, 1])
        self.assertEqual([v["interval"] for v in inputs], [5, 5])
        decisions = [v for v in events if v["event"] == "decision"]
        self.assertEqual(decisions[-1]["outcome"], "multikill")
        self.assertEqual(decisions[-1]["count"], 2)
        self.assertTrue(any(v["event"] == "playback" and v["played"] for v in events))
        text = self.lua.globals().addon.ExportDiagnostics()
        for forbidden in ("Player-Me", "Player-private-name", "private arbitrary chat"):
            self.assertNotIn(forbidden, text)
        # Replay the captured rule inputs through the actual Lua engine.
        self.run_lua('replay = addon.NewEngine(addon.db.options, addon.NewSession())')
        for item in inputs:
            self.lua.globals().at = item["at"]
            result = self.lua.eval('replay:Kill({}, at, "world")')
        self.assertEqual(result[1].count, 2)

    def test_secret_values_and_restricted_tables_never_serialize(self):
        self.run_lua("""
            addon.db.options.interval = mock.secret()
            addon.db.options.rules.gank = { _secretTable = true }
            addon.db.session.lastKill = mock.secret()
            addon.db.session.revenge = { _secretTable = true }
            addon.Diagnostic("safe", { count = mock.secret(), known = true })
            GetBuildInfo = function() return mock.secret(), mock.secret() end
            GetServerTime = function() return mock.secret() end
        """)
        self.report()
        capture = self.reports()[0]["capture"]
        self.assertNotIn("interval", capture["settings"])
        self.assertNotIn("lastKill", capture["state"])
        self.assertEqual(capture["settings"]["rules"]["gank"], {})
        self.assertEqual(capture["state"]["revengeCount"], 0)
        self.assertEqual(capture["clientVersion"], "unavailable")

    def test_export_ui_empty_state_long_pages_and_edit_protection(self):
        self.run_lua('addon.OpenSettings(); mock.find("Button", "Export diagnostics"):Click()')
        self.assertIn("No saved reports", self.lua.globals().mock.logs[len(self.lua.globals().mock.logs)])
        for number in range(20):
            self.report(str(number) + "é" * 900)
        expected = self.lua.globals().addon.ExportDiagnostics()
        self.run_lua("""
            mock.find("Button", "Export diagnostics"):Click()
            exportWindow = mock.find("Frame", "Export diagnostics")
            for _, f in ipairs(mock.frames) do
                if f.kind == "EditBox" and f.parent.parent == exportWindow then exportEdit = f end
            end
            assert(exportWindow:IsShown() and exportEdit.highlighted)
        """)
        chunks = []
        while True:
            chunk = self.lua.globals().exportEdit.GetText(self.lua.globals().exportEdit)
            self.assertLessEqual(len(chunk.encode()), 12000)
            if chunks and chunk == chunks[-1]:
                break
            chunks.append(chunk)
            self.run_lua('mock.find("Button", "Next page"):Click()')
        self.assertEqual("".join(chunks), expected)
        self.run_lua("""
            local original = exportEdit:GetText()
            exportEdit:SetText("accidental edit")
            assert(exportEdit:GetText() == original)
            exportEdit.scripts.OnCursorChanged(exportEdit, 0, -900, 0, 14)
            assert(exportEdit.parent:GetVerticalScroll() > 0)
            exportEdit.scripts.OnCursorChanged(exportEdit, 0, 0, 0, 14)
            assert(exportEdit.parent:GetVerticalScroll() == 0)
            mock.find("Button", "Previous page"):Click()
            exportEdit.scripts.OnEscapePressed(exportEdit)
            assert(not exportWindow:IsShown())
        """)

    def test_description_limit_rejects_without_truncating_or_losing_pending_capture(self):
        self.report("x" * 2001)
        self.assertEqual(self.reports(), [])
        self.report("shortened")
        self.assertEqual(self.reports()[0]["description"], "shortened")

    def test_macro_opens_prebuilt_unprotected_window_during_simulated_combat(self):
        self.run_lua("""
            InCombatLockdown = function() return true end
            CreateFrame = function() error("Macro must reuse prebuilt controls") end
            SlashCmdList.FOREVERPVPANNOUNCER(" report ")
            assert(mock.find("Frame", "Capture tester report"):IsShown())
            GetBuildInfo = function() return "1.60.1", "12345" end
            GetServerTime = function() return 1796448000 end
            C_AddOns = { GetAddOnMetadata = function() return "test-build" end }
            mock.find("Button", "Cancel"):Click()
        """)
        self.report()
        capture = self.reports()[0]["capture"]
        self.assertEqual((capture["clientVersion"], capture["clientBuild"], capture["addonVersion"]),
                         ("1.60.1", "12345", "test-build"))
        self.assertEqual(capture["capturedAt"], 1796448000)

if __name__ == "__main__":
    unittest.main()
