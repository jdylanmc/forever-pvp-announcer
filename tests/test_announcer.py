import unittest
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


class AnnouncerTest(unittest.TestCase):
    def setUp(self):
        self.start_runtime()

    def start_runtime(self, saved=None):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute((ROOT / "tests" / "wow_mock.lua").read_text())
        self.lua.execute("addon = {}")
        if saved is not None:
            self.lua.globals().ForeverPvPAnnouncerDB = self.lua.table_from(saved, recursive=True)
        for name in ("Rules.lua", "MediaCatalog.lua", "Audio.lua", "Soundboard.lua", "Changelog.lua", "Diagnostics.lua", "Settings.lua", "Main.lua"):
            load = self.lua.eval("function(code) return assert(loadstring(code)) end")
            load((ROOT / name).read_text())("ForeverPvPAnnouncer", self.lua.globals().addon)
        self.run_lua('mock.event("ADDON_LOADED", "ForeverPvPAnnouncer")')

    def run_lua(self, code):
        self.lua.execute(code)

    def test_changelog_is_embedded_and_does_not_change_sound_assignments(self):
        before = self.saved_state()
        self.run_lua("""
            addon.OpenSettings()
            mock.find("Button", "Changes"):Click()
            local label = mock.find("FontString", addon.CHANGELOG)
            assert(label.parent.parent.parent == addon.settings)
            assert(label.parent.parent:IsShown())
            assert(addon.CHANGELOG:find("## Unreleased", 1, true))
            mock.find("Button", "Soundboard"):Click()
            assert(not label.parent.parent:IsShown())
        """)
        self.assertEqual(self.saved_state(), before)

    def saved_state(self):
        def copy(value):
            if hasattr(value, "items"):
                return {key: copy(item) for key, item in value.items()}
            return value

        return copy(self.lua.globals().ForeverPvPAnnouncerDB)

    def test_rolling_window_escalates_and_resets_after_gap(self):
        self.run_lua("""
            local e = addon.engine
            assert(#e:Kill({}, 0, "world") == 0)
            assert(e:Kill({}, 1.9, "world")[1].count == 2)
            assert(e:Kill({}, 3.8, "world")[1].count == 3)
            assert(e:Kill({}, 5.8, "world")[1].count == 4)
            assert(#e:Kill({}, 7.81, "world") == 0)
            assert(e:Kill({}, 8, "world")[1].count == 2)
        """)

    def test_race_overrides_other_rules_without_losing_chain_or_revenge(self):
        self.run_lua("""
            local e = addon.engine
            e:Kill({}, 0, "world")
            e:Death("Player-Rival")
            e:Kill({}, 0.5, "world")
            local result = e:Kill({ guid = "Player-Rival", raceID = 5, difficulty = "red" }, 1, "world")
            assert(#result == 1 and result[1].key == "undead")
            assert(not e.session.revenge["Player-Rival"])
            local next = e:Kill({ raceID = 6 }, 2, "world")
            assert(#next == 1 and next[1].key == "tauren")
            assert(e.session.chain == 3)
        """)

    def test_revenge_consumed_once_then_rearmed(self):
        self.run_lua("""
            local e = addon.engine
            e:Death("Player-Rival")
            assert(e:Kill({ guid = "Player-Rival" }, 0, "world")[1].key == "revenge")
            assert(#e:Kill({ guid = "Player-Rival" }, 10, "world") == 0)
            e:Death("Player-Rival")
            assert(e:Kill({ guid = "Player-Rival" }, 20, "world")[1].key == "revenge")
        """)

    def test_rules_and_scopes_are_independent(self):
        self.run_lua("""
            addon.db.options.rules.gank.scope = "world"
            addon.db.options.rules.giant.scope = "battleground"
            assert(addon.engine:Kill({ difficulty = "grey" }, 0, "world")[1].key == "gank")
            assert(#addon.engine:Kill({ difficulty = "grey" }, 3, "battleground") == 0)
            assert(#addon.engine:Kill({ difficulty = "red" }, 6, "world") == 0)
            assert(addon.engine:Kill({ difficulty = "skull" }, 9, "battleground")[1].key == "giant")
            addon.db.options.enabled = false
            assert(#addon.engine:Kill({ difficulty = "red" }, 10, "battleground") == 0)
        """)

    def test_shared_credit_does_not_guess_victim_from_current_target(self):
        self.run_lua("""
            addon.db.options.credit = "shared"
            mock.units.target = { guid = "Player-Undead", player = true, enemy = true, raceID = 5, level = 70 }
            mock.event("PLAYER_TARGET_CHANGED")
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            mock.advance(1)
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            assert(addon.stats.unknownVictims == 2)
            assert(#mock.played == 1 and mock.played[1].path:find("double_kill.mp3", 1, true))
        """)

    def test_shared_and_personal_signals_do_not_double_count_honorable_kill(self):
        self.run_lua("""
            addon.db.options.credit = "shared"
            mock.units.target = { guid = "Player-Victim", player = true, enemy = true, level = 60, raceID = 1 }
            mock.event("PARTY_KILL", "Player-Me", "Player-Victim")
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            assert(addon.db.session.chain == 1 and #mock.played == 0)
            mock.advance(1)
            mock.event("PARTY_KILL", "Player-Me", "Player-Victim2")
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            assert(addon.db.session.chain == 2 and #mock.played == 1)
        """)

    def test_personal_mode_ignores_shared_credit_and_accepts_pet_kills(self):
        self.run_lua("""
            addon.db.options.credit = "personal"
            mock.units.target = { guid = "Player-Undead", player = true, enemy = true, raceID = 5, level = 60 }
            mock.event("PARTY_KILL", "Pet-Mine", "Player-Undead")
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            assert(addon.db.session.chain == 1)
            assert(#mock.played == 1 and mock.played[1].path:find("zombie_killing_spree.mp3", 1, true))
        """)

    def test_no_honor_gank_works_separately_from_shared_credit_chain(self):
        self.run_lua("""
            addon.db.options.credit = "shared"
            mock.units.target = { guid = "Player-Grey", player = true, enemy = true, level = 10, trivial = true }
            mock.event("PARTY_KILL", "Player-Me", "Player-Grey")
            assert(addon.db.session.chain == 0)
            assert(#mock.played == 1 and mock.played[1].path:find("assault.mp3", 1, true))
        """)

    def test_secret_identity_and_race_are_not_compared_or_saved(self):
        self.run_lua("""
            mock.units.target = { guid = mock.secret(), player = true, enemy = true,
                raceID = mock.secret(), level = mock.secret() }
            mock.event("PARTY_KILL", mock.secret(), mock.secret())
            mock.event("PLAYER_TARGET_CHANGED")
            assert(addon.stats.restricted > 0 and #mock.played == 0)
            mock.units.target.guid = "Player-Readable"
            mock.event("PLAYER_TARGET_CHANGED")
            SlashCmdList.FOREVERPVPANNOUNCER("probe")
            assert(addon.lastProbe:find("raceID=nil", 1, true))
        """)

    def test_only_readable_lethal_recap_arms_revenge(self):
        self.run_lua("""
            mock.recaps[42] = {
                { sourceGUID = "Player-NotKiller", overkill = -1 },
                { sourceGUID = "Player-Killer", overkill = 0 },
            }
            mock.event("PLAYER_DEAD")
            mock.event("CHAT_MSG_SYSTEM", "death |Hdeath:42|h")
            assert(addon.db.session.revenge["Player-Killer"])
            assert(not addon.db.session.revenge["Player-NotKiller"])
            mock.recaps[43] = { { sourceGUID = mock.secret(), overkill = 10 } }
            mock.advance(2)
            mock.event("PLAYER_DEAD")
            mock.event("CHAT_MSG_SYSTEM", "death |Hdeath:43|h")
            mock.advance(2)
            assert(#mock.played == 0)
        """)

    def test_battleground_entry_once_and_custom_voice(self):
        self.run_lua("""
            mock.event("PLAYER_ENTERING_WORLD", true, false)
            addon.AssignSound("warsong.mp3", "battleground:489")
            mock.context, mock.mapID = "battleground", 489
            mock.event("PLAYER_ENTERING_WORLD", false, false)
            assert(#mock.played == 1 and mock.played[1].path:find("capture_the_flag.mp3", 1, true))
            mock.event("PLAYER_ENTERING_WORLD", false, true)
            mock.event("PLAYER_ENTERING_WORLD", false, false)
            assert(#mock.played == 1)
            mock.context, mock.mapID = "world", 0
            mock.event("PLAYER_ENTERING_WORLD", false, false)
            mock.context, mock.mapID = "battleground", 489
            mock.event("PLAYER_ENTERING_WORLD", false, false)
            assert(#mock.played == 2)
        """)

    def test_reload_preserves_revenge_but_new_login_clears_it(self):
        self.run_lua("""
            addon.engine:Death("Player-Rival")
            mock.event("PLAYER_ENTERING_WORLD", false, true)
            assert(addon.db.session.revenge["Player-Rival"])
            mock.event("PLAYER_ENTERING_WORLD", true, false)
            assert(not addon.db.session.revenge["Player-Rival"])
        """)

    def test_saved_settings_and_session_survive_actual_lua_runtime_restart(self):
        self.run_lua("""
            addon.db.options.interval = 1.5
            addon.db.options.rules.undead.voice = "custom.ogg"
            addon.AssignSound("undead.mp3", nil)
            addon.AssignSound("custom.ogg", "undead")
            addon.engine:Death("Player-Rival")
        """)
        saved = self.saved_state()
        self.start_runtime(saved)
        self.run_lua("""
            mock.event("PLAYER_ENTERING_WORLD", false, true)
            assert(addon.db.options.interval == 1.5)
            assert(addon.db.options.rules.undead.voice == "custom.ogg")
            assert(addon.db.session.revenge["Player-Rival"])
        """)
        saved = self.saved_state()
        self.start_runtime(saved)
        self.run_lua("""
            mock.event("PLAYER_ENTERING_WORLD", true, false)
            assert(not addon.db.session.revenge["Player-Rival"])
            assert(addon.db.options.rules.undead.voice == "custom.ogg")
        """)

    def test_reload_preserves_active_chain(self):
        self.run_lua("""
            addon.db.options.credit = "shared"
            mock.event("PLAYER_ENTERING_WORLD", true, false)
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            mock.advance(1)
            mock.event("PLAYER_ENTERING_WORLD", false, true)
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            assert(addon.db.session.chain == 2)
            assert(#mock.played == 1)
        """)

    def test_gank_does_not_break_shared_honor_chain(self):
        self.run_lua("""
            addon.db.options.credit = "shared"
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            mock.advance(0.5)
            mock.units.target = { guid = "Player-Grey", player = true, enemy = true, level = 10, trivial = true }
            mock.event("PARTY_KILL", "Player-Me", "Player-Grey")
            mock.advance(0.5)
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            assert(addon.db.session.chain == 2)
            mock.advance(1)
            assert(#mock.played == 2)
        """)

    def test_disabled_race_falls_through_to_other_rules(self):
        self.run_lua("""
            addon.db.options.rules.undead.enabled = false
            addon.engine:Kill({}, 0, "world")
            local result = addon.engine:Kill({ raceID = 5, difficulty = "red" }, 1, "world")
            assert(#result == 2 and result[1].key == "giant" and result[2].key == "multikill")
        """)

    def test_shared_credit_with_readable_dead_enemy_can_use_race(self):
        self.run_lua("""
            addon.db.options.credit = "shared"
            mock.units.target = { guid = "Player-Tauren", player = true, enemy = true,
                raceID = 6, level = 60, dead = true }
            mock.event("PLAYER_PVP_KILLS_CHANGED", "target")
            assert(#mock.played == 1 and mock.played[1].path:find("ball_taken.mp3", 1, true))
        """)

    def test_stale_victim_metadata_does_not_trigger_race(self):
        self.run_lua("""
            addon.db.options.credit = "personal"
            mock.units.target = { guid = "Player-Tauren", player = true, enemy = true, raceID = 6, level = 60 }
            mock.event("PLAYER_TARGET_CHANGED")
            mock.units.target = nil
            mock.advance(121)
            mock.event("PARTY_KILL", "Player-Me", "Player-Tauren")
            assert(#mock.played == 0)
        """)

    def test_unrelated_party_kills_and_npcs_are_ignored(self):
        self.run_lua("""
            addon.db.options.credit = "personal"
            mock.event("PARTY_KILL", "Player-Other", "Player-Victim")
            mock.event("PARTY_KILL", "Player-Me", "Creature-Victim")
            assert(addon.db.session.chain == 0 and #mock.played == 0)
        """)

    def test_skull_and_red_level_boundary(self):
        self.run_lua("""
            addon.db.options.credit = "personal"
            mock.units.target = { guid = "Player-Orange", player = true, enemy = true, level = 64 }
            mock.event("PARTY_KILL", "Player-Me", "Player-Orange")
            assert(#mock.played == 0)
            mock.advance(3)
            mock.units.target = { guid = "Player-Red", player = true, enemy = true, level = 65 }
            mock.event("PARTY_KILL", "Player-Me", "Player-Red")
            assert(#mock.played == 1 and mock.played[1].path:find("looks-like-the-best-man-won.mp3", 1, true))
            mock.advance(3)
            mock.units.target = { guid = "Player-Skull", player = true, enemy = true, level = -1 }
            mock.event("PARTY_KILL", "Player-Me", "Player-Skull")
            assert(#mock.played == 2)
        """)

    def test_settings_change_behavior_and_preview_custom_voice(self):
        self.run_lua("""
            addon.AssignSound("Interface\\\\AddOns\\\\MyVoices\\\\custom.ogg", "gank")
            SlashCmdList.FOREVERPVPANNOUNCER("")
            mock.find("Button", "Advanced"):Click()
            mock.find("Button", "My / pet killing blows"):Click()
            assert(addon.db.options.credit == "shared")
            mock.find("CheckButton", "Grey-level gank"):Click()
            assert(not addon.db.options.rules.gank.enabled)
            mock.rowButton("Interface\\\\AddOns\\\\MyVoices\\\\custom.ogg", "Preview"):Click()
            assert(mock.played[1].path:find("custom.ogg", 1, true))
        """)

    def test_audio_failures_are_reported_and_do_not_block_later_announcements(self):
        self.run_lua("""
            mock.muted = true
            addon.Announce({ { key = "gank" } })
            assert(#mock.played == 0)
            local found
            for _, line in ipairs(mock.logs) do
                if line:find("Could not play", 1, true) then found = true end
            end
            assert(found)
            mock.muted = false
            addon.Announce({ { key = "revenge" } })
            assert(#mock.played == 1)
        """)

    def test_settings_validate_window_and_voice_paths(self):
        self.run_lua("""
            SlashCmdList.FOREVERPVPANNOUNCER("")
            mock.find("Button", "Advanced"):Click()
            local interval = mock.find("EditBox", "2")
            interval:SetText("0")
            interval:ClearFocus()
            assert(addon.db.options.interval == 2 and interval:GetText() == "2")
            interval:SetText("0.5")
            interval:ClearFocus()
            assert(addon.db.options.interval == 0.5)
            assert(not addon.AssignSound("..\\\\bad.mp3", "gank"))
            assert(not addon.AssignSound("bad.wav", "gank"))
        """)

    def test_settings_scope_cycle_affects_matching_rule(self):
        self.run_lua("""
            SlashCmdList.FOREVERPVPANNOUNCER("")
            mock.find("Button", "Advanced"):Click()
            mock.find("Button", "both"):Click()
            assert(addon.db.options.rules.gank.scope == "world")
            assert(#addon.engine:Kill({ difficulty = "grey" }, 0, "battleground") == 0)
            assert(addon.engine:Kill({ difficulty = "grey" }, 3, "world")[1].key == "gank")
        """)

    def test_five_minute_window_survives_reload_and_respects_boundary(self):
        self.run_lua("""
            addon.OpenSettings()
            mock.find("Button", "Advanced"):Click()
            local interval = mock.find("EditBox", "2")
            interval:SetText("300")
            interval:ClearFocus()
            assert(addon.db.options.interval == 300)
            interval:SetText("301")
            interval:ClearFocus()
            assert(addon.db.options.interval == 300 and interval:GetText() == "300")
        """)
        saved = self.saved_state()
        self.start_runtime(saved)
        self.run_lua("""
            assert(addon.db.options.interval == 300)
            local e = addon.engine
            assert(#e:Kill({}, 0, "world") == 0)
            assert(e:Kill({}, 300, "world")[1].count == 2)
            assert(#e:Kill({}, 600.01, "world") == 0)
        """)
        saved["options"]["interval"] = 301
        self.start_runtime(saved)
        self.run_lua("assert(addon.db.options.interval == 2)")

    def test_stop_cancels_pending_audio(self):
        self.run_lua("""
            addon.Announce({ { key = "gank" }, { key = "revenge" } })
            assert(#mock.played == 1)
            SlashCmdList.FOREVERPVPANNOUNCER("stop")
            mock.advance(5)
            assert(#mock.played == 1 and #mock.stopped == 1)
        """)

    def test_queue_keeps_multiple_matching_announcements_sequential(self):
        self.run_lua("""
            addon.engine:Kill({}, 0, "world")
            addon.db.session.revenge["Player-Rival"] = true
            local items = addon.engine:Kill({ guid = "Player-Rival", difficulty = "red" }, 1, "world")
            assert(#items == 3)
            addon.Announce(items)
            assert(#mock.played == 1)
            mock.advance(1)
            assert(#mock.played == 3)
        """)

    def test_arenas_and_dungeons_do_not_fire_pvp_rules(self):
        self.run_lua("""
            addon.db.options.credit = "personal"
            mock.units.target = { guid = "Player-Tauren", player = true, enemy = true, raceID = 6, level = 70 }
            for _, context in ipairs({ "arena", "dungeon" }) do
                mock.context = context
                mock.event("PARTY_KILL", "Player-Me", "Player-Tauren")
                mock.event("PLAYER_ENTERING_WORLD", false, false)
            end
            assert(#mock.played == 0)
        """)

    def test_default_personal_events_use_cached_victim_after_target_changes(self):
        self.run_lua("""
            assert(addon.db.options.credit == "personal")
            mock.units.target = { guid = "Player-Tauren", player = true, enemy = true, raceID = 6, level = 60 }
            mock.event("PLAYER_TARGET_CHANGED")
            mock.units.target = { guid = "Player-Other", player = true, enemy = true, raceID = 1, level = 60 }
            mock.event("PLAYER_TARGET_CHANGED")
            mock.event("PARTY_KILL", "Player-Me", "Player-Tauren")
            mock.event("PLAYER_PVP_KILLS_CHANGED", "player")
            assert(addon.db.session.chain == 1 and #mock.played == 1)
            assert(mock.played[1].path:find("ball_taken.mp3", 1, true))
        """)

    def test_full_multikill_ladder_and_eight_plus_cap(self):
        self.run_lua("""
            for count = 1, 10 do
                mock.event("PARTY_KILL", "Player-Me", "Player-" .. count)
                mock.advance(0.5)
            end
            local expected = { "double_kill.mp3", "triple_kill.mp3", "overkill.mp3", "killtacular.mp3",
                "killtrocity.mp3", "killimanjaro.mp3", "killtastrophe.mp3",
                "killtastrophe.mp3", "killtastrophe.mp3" }
            assert(#mock.played == #expected)
            for index, name in ipairs(expected) do
                assert(mock.played[index].path:find(name, 1, true), name)
            end
        """)

    def test_giant_pool_rotates_and_preview_does_not_advance_it(self):
        self.run_lua("""
            for voice, eventID in pairs(addon.db.options.assignments) do
                if eventID == "giant" then addon.AssignSound(voice, nil) end
            end
            addon.AssignSound("giant.mp3", "giant")
            addon.AssignSound("score-one-for-the-big-guy.mp3", "giant")
            for _, item in ipairs({ { key = "giant" }, { key = "giant", voice = "owned.mp3" },
                { key = "giant" }, { key = "giant" }, { key = "giant" } }) do
                addon.Announce({ item }); mock.advance(1)
            end
            for index, name in ipairs({ "looks-like-the-best-man-won.mp3", "owned.mp3",
                "score-one-for-the-big-guy.mp3", "looks-like-the-best-man-won.mp3", "score-one-for-the-big-guy.mp3" }) do
                assert(mock.played[index].path:find(name, 1, true))
            end
            addon.AssignSound("giant.mp3", nil)
            addon.AssignSound("score-one-for-the-big-guy.mp3", nil)
            addon.Announce({ { key = "giant" } })
            assert(#mock.played == 5)
        """)

    def test_soundboard_assignment_menu_needs_no_filename_typing(self):
        self.run_lua("""
            SlashCmdList.FOREVERPVPANNOUNCER("")
            mock.rowButton("whos-next.mp3", "Unassigned"):Click()
            mock.choose("Undead kill")
            assert(addon.db.options.assignments["whos-next.mp3"] == "undead")
            mock.rowButton("whos-next.mp3", "Preview"):Click()
            assert(mock.played[1].path:find("whos-next.mp3", 1, true))
            mock.rowButton("whos-next.mp3", "Undead kill"):Click()
            mock.choose("Unassigned")
            assert(not addon.db.options.assignments["whos-next.mp3"])
        """)

    def test_victory_only_for_winning_battleground_team_once(self):
        self.run_lua("""
            mock.event("PLAYER_ENTERING_WORLD", true, false)
            mock.context, mock.mapID, mock.team = "battleground", 489, 1
            mock.event("PLAYER_ENTERING_WORLD", false, false)
            mock.advance(1)
            mock.winner = 1
            mock.event("PVP_MATCH_COMPLETE", 1, 600)
            mock.event("UPDATE_BATTLEFIELD_SCORE")
            assert(#mock.played == 2 and mock.played[2].path:find("good-game.mp3", 1, true))
            mock.event("PLAYER_ENTERING_WORLD", false, true)
            mock.event("UPDATE_BATTLEFIELD_SCORE")
            assert(#mock.played == 2)
        """)

    def test_defeats_draws_restricted_teams_and_arenas_do_not_announce_victory(self):
        self.run_lua("""
            mock.context, mock.team = "battleground", 0
            for _, winner in ipairs({ 1, 255 }) do
                addon.db.session.resultSeen = nil
                mock.winner = winner
                mock.event("UPDATE_BATTLEFIELD_SCORE")
            end
            addon.db.session.resultSeen = nil
            mock.team, mock.winner = mock.secret(), 0
            mock.event("PVP_MATCH_COMPLETE", 0)
            assert(not addon.db.session.resultSeen)
            mock.context, mock.team = "arena", 0
            mock.event("PVP_MATCH_COMPLETE", 0)
            assert(#mock.played == 0)
        """)

    def test_victory_retries_when_result_is_not_yet_available(self):
        self.run_lua("""
            mock.context, mock.team = "battleground", 0
            mock.event("PVP_MATCH_COMPLETE", 0)
            assert(#mock.played == 0)
            mock.winner = 0
            mock.event("UPDATE_BATTLEFIELD_SCORE")
            assert(#mock.played == 1)
        """)

    def test_late_recap_and_unambiguous_seen_name_can_arm_revenge(self):
        self.run_lua("""
            mock.units.target = { guid = "Player-Rival", player = true, enemy = true,
                name = "Rival", surname = "Hunter", level = 60 }
            mock.event("PLAYER_TARGET_CHANGED")
            mock.event("PLAYER_DEAD")
            mock.event("CHAT_MSG_SYSTEM", "death |Hdeath:90|h")
            mock.recaps[90] = { { sourceName = "Rival Hunter", overkill = 0 } }
            mock.advance(2)
            assert(addon.db.session.revenge["Player-Rival"])
            mock.event("PARTY_KILL", "Player-Me", "Player-Rival")
            assert(mock.played[1].path:find("owned.mp3", 1, true))
        """)

    def test_ambiguous_names_and_explicit_creature_guid_do_not_arm_revenge(self):
        self.run_lua("""
            for index = 1, 2 do
                mock.units.target = { guid = "Player-" .. index, player = true, enemy = true,
                    name = "Same", level = 60 }
                mock.event("PLAYER_TARGET_CHANGED")
            end
            mock.recaps[91] = { { sourceName = "Same", overkill = 0 } }
            mock.event("PLAYER_DEAD")
            mock.event("CHAT_MSG_SYSTEM", "death |Hdeath:91|h")
            mock.advance(4)
            assert(next(addon.db.session.revenge) == nil)
            mock.recaps[92] = { { sourceGUID = "Creature-1", sourceName = "Same", overkill = 0 } }
            mock.event("PLAYER_DEAD")
            mock.event("CHAT_MSG_SYSTEM", "death |Hdeath:92|h")
            mock.advance(4)
            assert(next(addon.db.session.revenge) == nil)
        """)

    def test_removed_pool_clips_and_map_overrides_stay_removed_after_reload(self):
        self.run_lua("""
            addon.db.options.rules.giant.pool = { "owned.mp3" }
            addon.db.options.battlegrounds["489"] = nil
            addon.db.options.credit = "shared"
        """)
        self.start_runtime(self.saved_state())
        self.run_lua("""
            assert(#addon.db.options.rules.giant.pool == 1)
            assert(addon.db.options.rules.giant.pool[1] == "owned.mp3")
            assert(addon.db.options.battlegrounds["489"] == nil)
            assert(addon.db.options.credit == "shared")
        """)

    def test_upgrading_old_settings_selects_personal_and_preserves_custom_voices(self):
        self.start_runtime({
            "options": {
                "credit": "shared",
                "rules": {"revenge": {"voice": "owned.mp3"}},
                "battlegrounds": {"489": "lets-rock.mp3"},
            },
        })
        self.run_lua("""
            assert(addon.db.options.credit == "personal")
            assert(addon.db.options.rules.revenge.voice == "owned.mp3")
            assert(addon.db.options.battlegrounds["489"] == "lets-rock.mp3")
            assert(addon.db.options.battlegrounds["529"] == "arathi.mp3")
            assert(#addon.db.options.rules.giant.pool == 2)
        """)

    def test_reviving_cancels_pending_recap_attribution(self):
        self.run_lua("""
            mock.event("PLAYER_DEAD")
            mock.event("CHAT_MSG_SYSTEM", "death |Hdeath:93|h")
            mock.event("PLAYER_UNGHOST")
            mock.recaps[93] = { { sourceGUID = "Player-Old", overkill = 20 } }
            mock.advance(4)
            assert(next(addon.db.session.revenge) == nil)
        """)

    def test_slash_opens_native_settings_canvas_with_controls_directly_inside(self):
        self.run_lua("""
            assert(mock.category.frame == addon.settings and mock.category.registered)
            assert(addon.settings.hidden)
            SlashCmdList.FOREVERPVPANNOUNCER("")
            assert(mock.openCategory == addon.settingsCategory:GetID())
            assert(not addon.settings.hidden)
            assert(not addon.settings.scripts.OnDragStart)
            assert(not addon.settings.TitleText)
            mock.find("Button", "Advanced"):Click()
            local check = mock.find("CheckButton", "Enable announcements")
            assert(check.parent.parent.parent.parent == addon.settings)
            for _, frame in ipairs(mock.frames) do
                assert(frame.text ~= "Open announcer settings")
            end
            check:Click()
            assert(not addon.db.options.enabled)
        """)

    def test_native_canvas_reopens_with_saved_values_and_fits_narrow_panels(self):
        self.run_lua("""
            SlashCmdList.FOREVERPVPANNOUNCER("")
            mock.find("Button", "Advanced"):Click()
            local check = mock.find("CheckButton", "Enable announcements")
            check:Click()
            addon.settings:Hide()
            SlashCmdList.FOREVERPVPANNOUNCER("")
            assert(not check:GetChecked() and not addon.db.options.enabled)
            local scroll
            for _, frame in ipairs(mock.frames) do
                if frame.kind == "ScrollFrame" and frame.parent == addon.settings then scroll = frame end
            end
            scroll:SetWidth(585)
            scroll.scripts.OnSizeChanged()
            assert(scroll.scrollChild.scale == 0.75)
            scroll:SetWidth(1000)
            scroll.scripts.OnSizeChanged()
            assert(scroll.scrollChild.scale == 1)
        """)

    def test_header_controls_fit_native_canvas_without_overlapping_title(self):
        self.run_lua("""
            addon.OpenSettings()
            local stop = mock.find("Button", "Stop audio")
            local changes = mock.find("Button", "Changes")
            local title = mock.find("FontString", "PvP Soundboard")
            for _, width in ipairs({ 520, 600, 800, 1000 }) do
                addon.settings:SetWidth(width)
                if addon.settings.scripts.OnSizeChanged then
                    addon.settings.scripts.OnSizeChanged(addon.settings)
                end
                for _, button in ipairs({ stop, changes, mock.find("Button", "Advanced") }) do
                    local scale = button.parent.scale or 1
                    assert((button.point[2] + button:GetWidth()) * scale <= width,
                        "Header button exceeds native canvas: " .. button:GetText())
                end
            end
            assert(title.point[2] + title:GetWidth() <= stop.point[2])
            assert(stop.point[2] + stop:GetWidth() <= changes.point[2])
            assert(stop.point[3] == changes.point[3])
        """)

    def test_removed_audio_selections_are_repaired_without_resetting_preferences(self):
        self.run_lua("""
            local o = addon.db.options
            o.enabled, o.credit, o.interval, o.channel = false, "shared", 4, "Master"
            o.rules.gank.voice, o.rules.gank.enabled, o.rules.gank.scope = "damn-im-good.mp3", false, "world"
            o.rules.giant.pool = { "owned.mp3", "what-the-fuck.mp3", "good-game.mp3" }
            o.rules.giant.rotate = false
            o.rules.tauren.voice = "Interface\\\\AddOns\\\\Custom\\\\BALL_TAKEN.MP3"
            o.doubleVoice = "hey-asshole.mp3"
            o.tripleVoice = "Interface\\\\AddOns\\\\ForeverPvPAnnouncer\\\\Media\\\\DAMN-IM-GOOD.MP3"
            o.ladder["5"] = "quit-bleedin-pussy.mp3"
            o.battlegrounds["489"] = "son-of-a-bitch.mp3"
            o.battlegrounds["100"] = "what-the-hell-was-that.mp3"
        """)
        self.start_runtime(self.saved_state())
        self.run_lua("""
            local o = addon.db.options
            assert(not o.enabled and o.credit == "shared" and o.interval == 4 and o.channel == "Master")
            assert(o.rules.gank.voice == "gank.mp3" and not o.rules.gank.enabled and o.rules.gank.scope == "world")
            assert(#o.rules.giant.pool == 2 and o.rules.giant.pool[1] == "owned.mp3"
                and o.rules.giant.pool[2] == "good-game.mp3" and not o.rules.giant.rotate)
            assert(o.rules.tauren.voice == "Interface\\\\AddOns\\\\Custom\\\\BALL_TAKEN.MP3")
            assert(o.doubleVoice == "double.mp3" and o.tripleVoice == "triple.mp3")
            assert(o.ladder["5"] == "killtacular.mp3")
            assert(o.battlegrounds["489"] == "warsong.mp3" and o.battlegrounds["100"] == nil)
        """)

    def test_removed_clips_cannot_be_selected_or_previewed(self):
        self.run_lua("""
            assert(not addon.VoicePath("DAMN-IM-GOOD.MP3"))
            addon.Announce({ { key = "giant", voice = "what-the-fuck.mp3" } })
            assert(#mock.played == 0)
            assert(addon.VoicePath("assault.mp3"))
            assert(addon.VoicePath("ball_taken.mp3"))
        """)

    def test_reassigning_one_sound_moves_it_instead_of_adding_another_event(self):
        self.run_lua("""
            addon.AssignSound("assault.mp3", nil)
            addon.AssignSound("whos-next.mp3", "gank")
            addon.Announce({ { key = "gank" } }); mock.advance(1)
            assert(mock.played[1].path:find("whos-next.mp3", 1, true))
            addon.AssignSound("whos-next.mp3", "revenge")
            addon.Announce({ { key = "gank" } })
            assert(#mock.played == 1)
            assert(addon.db.options.assignments["whos-next.mp3"] == "revenge")
            assert(not addon.AssignSound("whos-next.mp3", "nonexistent"))
        """)

    def test_aliases_are_one_sound_with_one_assignment(self):
        self.run_lua("""
            addon.AssignSound("tauren.mp3", "victory")
            assert(addon.db.options.assignments["ball_taken.mp3"] == "victory")
            assert(not addon.db.options.assignments["tauren.mp3"])
            local count = 0
            for _, voice in ipairs(addon.AllSounds()) do
                if voice == "ball_taken.mp3" or voice == "tauren.mp3" then count = count + 1 end
            end
            assert(count == 1)
            addon.AssignSound("Interface\\\\AddOns\\\\ForeverPvPAnnouncer\\\\Media\\\\ball_taken.mp3", nil)
            assert(not addon.db.options.assignments["ball_taken.mp3"])
        """)

    def test_unassigned_race_does_not_swallow_other_kill_events(self):
        self.run_lua("""
            addon.AssignSound("undead.mp3", nil)
            addon.engine:Kill({}, 0, "world")
            local result = addon.engine:Kill({ raceID = 5, difficulty = "red" }, 1, "world")
            assert(#result == 2 and result[1].key == "giant" and result[2].key == "multikill")
        """)

    def test_empty_soundboard_stays_empty_across_runtime_restart(self):
        self.run_lua("""
            for voice in pairs(addon.db.options.assignments) do addon.AssignSound(voice, nil) end
        """)
        self.start_runtime(self.saved_state())
        self.run_lua("""
            assert(next(addon.db.options.assignments) == nil)
            addon.Announce({ { key = "multikill", count = 2 }, { key = "undead" }, { key = "victory" } })
            assert(#mock.played == 0)
        """)

    def test_migration_preserves_active_customizations_and_redundant_map_fallback(self):
        saved = self.saved_state()
        saved.pop("soundboardVersion")
        for key in ("assignments", "removalMarks", "mapEvents"):
            saved["options"].pop(key)
        self.start_runtime(saved)
        self.run_lua("""
            addon.db.soundboardVersion = nil
            local o = addon.db.options
            o.assignments = {}
            o.rules.battleground.voice = "capture_the_flag.mp3"
            o.rules.giant.pool = { "giant.mp3", "looks-like-the-best-man-won.mp3", "score-one-for-the-big-guy.mp3" }
            o.rules.giant.rotate = true
            o.rules.giant.voice = "good-game.mp3"
            o.rules.victory.voice = "hail_to_the_king.mp3"
            o.ladder["8"] = "rampage.mp3"
            o.interval, o.credit, o.channel, o.debug = 3, "shared", "Master", true
        """)
        self.start_runtime(self.saved_state())
        self.run_lua("""
            local o = addon.db.options
            assert(o.assignments["capture_the_flag.mp3"] == "battleground")
            assert(o.assignments["looks-like-the-best-man-won.mp3"] == "giant")
            assert(o.assignments["score-one-for-the-big-guy.mp3"] == "giant")
            assert(o.assignments["hail_to_the_king.mp3"] == "victory")
            assert(o.assignments["rampage.mp3"] == "kill8")
            assert(not o.assignments["good-game.mp3"])
            assert(o.interval == 3 and o.credit == "shared" and o.channel == "Master" and o.debug)
            addon.Announce({ { key = "battleground", mapID = 489 } })
            assert(mock.played[1].path:find("capture_the_flag.mp3", 1, true))
            for _, line in ipairs(mock.logs) do assert(not line:find("Soundboard conflict", 1, true)) end
        """)

    def test_marked_sounds_keep_assignments_preview_and_playback_after_reload(self):
        self.run_lua("""
            addon.MarkSound("tauren.mp3", true)
            addon.MarkSound("whos-next.mp3", true)
        """)
        self.start_runtime(self.saved_state())
        self.run_lua("""
            local o = addon.db.options
            assert(o.removalMarks["ball_taken.mp3"] and o.removalMarks["whos-next.mp3"])
            assert(o.assignments["ball_taken.mp3"] == "tauren")
            assert(not o.assignments["whos-next.mp3"])
            addon.Announce({ { key = "tauren" } }); mock.advance(1)
            addon.PreviewSound("whos-next.mp3")
            assert(#mock.played == 2 and mock.played[1].path:find("ball_taken.mp3", 1, true)
                and mock.played[2].path:find("whos-next.mp3", 1, true))
            addon.MarkSound("tauren.mp3", false)
            assert(not o.removalMarks["ball_taken.mp3"] and o.assignments["ball_taken.mp3"] == "tauren")
        """)

    def test_soundboard_rows_move_between_assigned_top_and_unused_bottom(self):
        self.run_lua("""
            SlashCmdList.FOREVERPVPANNOUNCER("")
            local header
            for _, frame in ipairs(mock.frames) do
                if frame.kind == "FontString" and frame.text:find("^Unused sounds") then header = frame end
            end
            assert(mock.row("whos-next.mp3").point[3] < header.point[3])
            mock.rowButton("whos-next.mp3", "Unassigned"):Click()
            mock.choose("Undead kill")
            assert(mock.row("whos-next.mp3").point[3] > header.point[3])
            mock.rowButton("whos-next.mp3", "Undead kill"):Click()
            mock.choose("Unassigned")
            assert(mock.row("whos-next.mp3").point[3] < header.point[3])
        """)

    def test_soundboard_has_no_removal_controls_and_preserves_saved_marks(self):
        self.run_lua("""
            addon.MarkSound("tauren.mp3", true)
            addon.MarkSound("whos-next.mp3", true)
        """)
        self.start_runtime(self.saved_state())
        self.run_lua("""
            SlashCmdList.FOREVERPVPANNOUNCER("")
            for _, frame in ipairs(mock.frames) do
                if frame.kind == "CheckButton" then
                    for _, child in ipairs(frame.children) do
                        assert(child.text ~= "Remove later" and child.text ~= "Marked only")
                    end
                end
            end
            local assigned = 0
            for _ in pairs(addon.db.options.assignments) do assigned = assigned + 1 end
            mock.find("FontString", assigned .. " assigned / " .. (#addon.AllSounds() - assigned) .. " unused")
            for _, voice in ipairs(addon.AllSounds()) do
                assert(not mock.row(voice).hidden)
                for _, child in ipairs(mock.row(voice).children) do
                    assert(child.kind ~= "CheckButton")
                end
            end
            addon.Announce({ { key = "tauren" } })
            mock.advance(1)
            mock.rowButton("whos-next.mp3", "Preview"):Click()
            local o = addon.db.options
            assert(o.removalMarks["ball_taken.mp3"] and o.removalMarks["whos-next.mp3"])
            assert(o.assignments["ball_taken.mp3"] == "tauren" and not o.assignments["whos-next.mp3"])
            assert(#mock.played == 2 and mock.played[1].path:find("ball_taken.mp3", 1, true)
                and mock.played[2].path:find("whos-next.mp3", 1, true))
        """)

    def test_soundboard_search_filters_without_changing_assignments(self):
        self.run_lua("""
            SlashCmdList.FOREVERPVPANNOUNCER("")
            local search = mock.find("EditBox", "")
            search:SetText("ball taken")
            assert(not mock.row("tauren.mp3").hidden and mock.row("whos-next.mp3").hidden)
            assert(addon.db.options.assignments["ball_taken.mp3"] == "tauren")
            search:SetText("")
            assert(not mock.row("whos-next.mp3").hidden)
        """)

    def test_added_battleground_event_can_be_assigned_and_empty_override_falls_back(self):
        self.run_lua("""
            assert(addon.AddMapEvent("123"))
            assert(not addon.AddMapEvent("-1"))
            addon.AssignSound("whos-next.mp3", "battleground:123")
            addon.Announce({ { key = "battleground", mapID = 123 } }); mock.advance(1)
            assert(mock.played[1].path:find("whos-next.mp3", 1, true))
            addon.AssignSound("whos-next.mp3", nil)
            addon.Announce({ { key = "battleground", mapID = 123 } })
            assert(mock.played[2].path:find("lets-rock.mp3", 1, true))
        """)

    def test_refreshing_assignments_does_not_accumulate_ui_frames(self):
        self.run_lua("""
            SlashCmdList.FOREVERPVPANNOUNCER("")
            local count = #mock.frames
            for index = 1, 5 do
                mock.rowButton("whos-next.mp3", "Unassigned"):Click()
                mock.choose("Undead kill")
                mock.rowButton("whos-next.mp3", "Undead kill"):Click()
                mock.choose("Unassigned")
            end
            assert(#mock.frames == count)
        """)

    def test_nested_custom_audio_path_is_retained_and_playable(self):
        self.run_lua("""
            local path = "Interface\\\\AddOns\\\\ForeverPvPAnnouncer\\\\Media\\\\Custom\\\\voice.ogg"
            assert(addon.AssignSound(path, "revenge"))
            assert(addon.db.options.assignments[path] == "revenge")
            addon.PreviewSound(path)
            assert(mock.played[1].path == path)
            addon.AssignSound(path, nil)
            local found
            for _, voice in ipairs(addon.AllSounds()) do if voice == path then found = true end end
            assert(found and not addon.db.options.assignments[path])
        """)


if __name__ == "__main__":
    unittest.main()
