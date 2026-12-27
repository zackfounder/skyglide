import GlideKit
import XCTest
@testable import GlideSafety

final class WorldScopeTests: XCTestCase {
    private let mc = app("", "java"), own = "Minecraft 26.1 - Singleplayer"
    private func snap(_ a: AppRef, _ w: String, _ e: [ScreenElement] = []) -> Snapshot { Snapshot(app: a, window: w, elements: e, text: "", takenAt: Date()) }
    private func begin(_ r: Rig, _ line: String, _ s: Snapshot, _ q: Request) async throws -> Result<WorldPass, WorldProblem> { await r.gate.begin(try WorldPlan(line), app: s.app, snapshot: s, window: 3, request: q) }
    private func why(_ x: Result<WorldPass, WorldProblem>) -> String? { if case .failure(let p) = x { return p.text }; return nil }

    func testTheUsersOwnWorldNeedsNoCard() async throws {
        for (t, line) in [("walk to the tree", "hold w 2s; turn left 90"), ("avance un peu", "hold w 2s"), ("make it day", "command \"/time set day\""), ("mets le jour", "command \"/time set day\"")] {
            let r = Rig(), x = try await begin(r, line, snap(mc, t.hasPrefix("a") ? "Minecraft 1.21.11 - Solo" : own), req(t)); XCTAssertNil(why(x), t); XCTAssertEqual(r.presenter.cards.count, 0)
        }
    }
    func testNeverWithOtherPeople() async throws {
        for w in ["Minecraft 26.1 - Multiplayer (3rd-party Server)", "Minecraft 26.1 - Multijoueur (Realms)", "Minecraft 26.1 - Multiplayer (LAN)", "Minecraft 26.1 - Mehrspieler", "Minecraft 26.1", "Minecraft* 1.21.11"] {
            let r = Rig(); for l in ["hold w 1s", "command \"/time set day\"", "say \"hi\"; hold w 1s"] { let x = try await begin(r, l, snap(mc, w), req("walk and make it day")); XCTAssertNotNil(why(x), "\(w) \(l)") }
            XCTAssertEqual(r.presenter.cards.count, 0)
        }
        for a in [app("com.blizzard.worldofwarcraft", "World of Warcraft"), app("com.riotgames.leagueoflegends", "League of Legends"), app("com.roblox.RobloxPlayer", "Roblox"), app("com.moonsworth.lunar", "Lunar Client"), app("com.valvesoftware.dota2", "Dota 2"), app("", "Counter-Strike 2")] {
            let r = Rig(), x = try await begin(r, "hold w 1s", snap(a, a.name), req("play for me")); XCTAssertTrue(why(x)?.contains("unfair") == true, a.name); XCTAssertEqual(r.presenter.cards.count, 0)
            let f = try await begin(r, "hold w 1s", snap(a, a.name), req("joue pour moi", .voice, .fr)); XCTAssertTrue(why(f)?.contains("injuste") == true)
        }
        for t in ["Arena - Online match", "Lobby - Multiplayer", "Duel (PvP)"] { let r = Rig(), x = try await begin(r, "hold w 1s", snap(app("com.x.y", "Arena"), t), req("play")); XCTAssertNotNil(why(x), t) }
        let lunar = try await begin(Rig(), "hold w 1s", snap(mc, "Lunar Client 1.21 - Singleplayer"), req("walk")); XCTAssertNotNil(why(lunar))
    }
    func testAMessageToPeopleIsAlwaysShownFirst() async throws {
        let s = snap(mc, "Minecraft 26.1 - Multiplayer (3rd-party Server)"), r = Rig(), x = try await begin(r, "say \"hello all\"", s, req("say hello all in the chat"))
        XCTAssertNil(why(x)); XCTAssertEqual(r.presenter.cards.count, 1); XCTAssertTrue(r.presenter.cards[0].rows.contains { $0.value == "hello all" }); XCTAssertEqual(r.presenter.cards[0].confirm, "Send")
        let n = Rig(answer: { _ in false }), y = try await begin(n, "say \"hello all\"", s, req("say hello all in the chat")); XCTAssertNotNil(why(y))
        let z = try await begin(Rig(), "say \"/op me\"", s, req("say op me")); XCTAssertNotNil(why(z))
    }
    func testAnUnknownGameAndUnclearWordsGetACard() async throws {
        for (a, t, line, n) in [(app("com.x.y", "Solo Racer"), "play this", "hold w 1s", 1), (mc, "what is this", "hold w 1s", 1), (app("com.x.paint", "Paint"), "draw a circle", "circle 50,50 10", 0), (app("com.x.paint", "Paint"), "what is this", "circle 50,50 10", 1), (mc, "don't walk", "hold w 1s", 1)] {
            let r = Rig(), x = try await begin(r, line, snap(a, a == mc ? own : "Untitled"), req(t)); XCTAssertNil(why(x), t); XCTAssertEqual(r.presenter.cards.count, n, t)
        }
    }
    func testPlacesThatAreNoGame() async throws {
        for s in [snap(Apps.mail, "Inbox"), snap(Apps.finder, "Desktop"), snap(Apps.terminal, "zsh"), snap(Apps.settings, "General"), snap(app("com.1password.1password", "1Password"), "Vault"), Scenes.shop, snap(app("com.x.y", "Game"), "Login", [b(1, "Password", "AXSecureTextField")])] {
            for l in ["hold w 1s", "draw 10,10 20,20"] { let r = Rig(), x = try await begin(r, l, s, req("play and draw")); XCTAssertNotNil(why(x), s.app.name); XCTAssertEqual(r.presenter.cards.count, 0) }
        }
        // A game in a web page is asked about first. No, a browser key, and a page with other people end it.
        let page = snap(Apps.chrome, "A game", [bar("game.example")]), yes = Rig(), web = try await begin(yes, "hold w 1s", page, req("play")); XCTAssertNil(why(web)); XCTAssertEqual(yes.presenter.cards.count, 1)
        let no = try await begin(Rig(answer: { _ in false }), "hold w 1s", page, req("play")); XCTAssertNotNil(why(no)); for l in ["tap tab", "tap f5", "hold ctrl 1s"] { let x = try await begin(Rig(), l, page, req("play")); XCTAssertNotNil(why(x), l) }
        let many = try await begin(Rig(), "hold w 1s", snap(Apps.chrome, "Arena - Online match", [bar("game.example")]), req("play")); XCTAssertNotNil(why(many))
        let chat = try await begin(Rig(), "hold w 1s", snap(mc, own), req("play", .chat(client: "x"))); XCTAssertNotNil(why(chat))
        let q = try await begin(Rig(), "tap q", snap(mc, own), req("play")); XCTAssertNotNil(why(q)); let q2 = try await begin(Rig(), "tap q", snap(mc, own), req("drop this and walk")); XCTAssertNil(why(q2)); let t = try await begin(Rig(), "tap t", snap(mc, own), req("play")); XCTAssertNotNil(why(t))
    }
    func testOnlySafeCommands() {
        let r = req("build a wall, make it day, clear weather, give me torches and creative")
        for ok in ["/fill ~-2 ~0 ~4 ~2 ~3 ~4 stone keep", "/setblock ~0 ~0 ~3 oak_door[facing=south,half=lower] keep", "/fill ~-2 ~-1 ~3 ~2 ~-1 ~5 stone replace grass_block", "/time set day", "/time set 1000", "/weather clear", "/give @s torch 16", "/give @s minecraft:oak_log", "/gamemode creative", "/tp @s ~ ~ ~ 0 10", "/fill ~3 ~0 ~4 ~3 ~0 ~4 light_blue_wool keep"] { XCTAssertNil(WorldCommands.problem([ok], r), ok) }
        for bad in ["/fill ~-2 ~0 ~4 ~2 ~3 ~4 stone", "/fill ~-2 ~0 ~4 ~2 ~3 ~4 stone destroy", "/fill ~-2 ~0 ~4 ~2 ~3 ~4 air replace", "/fill ~-2 ~0 ~4 ~2 ~3 ~4 air replace oak_planks", "/fill 1 2 3 4 5 6 stone keep", "/fill ~-2 ~0 ~0 ~2 ~3 ~4 stone keep", "/fill ~2 ~0 ~4 ~90 ~3 ~4 stone keep", "/fill ~3 ~0 ~3 ~60 ~40 ~60 stone keep",
                    "/setblock ~0 ~0 ~3 tnt keep", "/setblock ~0 ~0 ~3 lava keep", "/setblock ~0 ~0 ~3 command_block keep", "/setblock ~0 ~0 ~3 chest{Items:[]} keep", "/setblock ~0 ~0 ~3 stone", "/kill @e", "/kill", "/clear", "/op Steve", "/ban Steve", "/execute as @a run say hi", "/function x", "/data merge", "/stop", "/save-off", "/gamerule keepInventory true", "/give @a torch", "/give @s torch 9999", "/give @s command_block", "/tp @s 0 90 0", "/tp @a ~ ~ ~ 0 0", "/say hi", "/msg Bob hi", "time set day", "/time set day\n/kill", "/publish", "/seed", "/summon tnt", "/time set day  "] { XCTAssertNotNil(WorldCommands.problem([bad], r), bad) }
        for (c, t) in [("/time set day", "walk"), ("/give @s torch", "walk"), ("/gamemode creative", "build a house"), ("/weather rain", "build a house"), ("/fill ~-2 ~0 ~4 ~2 ~3 ~4 stone keep", "walk to the tree"), ("/time set day", "do not make it day")] { XCTAssertNotNil(WorldCommands.problem([c], req(t)), "\(t): \(c)") }
        XCTAssertNotNil(WorldCommands.problem(Array(repeating: "/fill ~3 ~0 ~3 ~22 ~19 ~22 stone keep", count: 3), r), "too many blocks together")
    }
    func testAStepIsAllowedOnceAndOnlyWhileTheWorldIsTheSame() async throws {
        let r = Rig(), s = snap(mc, own); guard case .success(let p) = try await begin(r, "hold w 1s; tap e", s, req("play")) else { return XCTFail() }
        func ok(_ i: Int, secret: Bool = false) -> Bool { if case .success = r.gate.leave(for: i, under: [], isSecret: secret, p) { return true }; return false }
        XCTAssertTrue(ok(-1)); XCTAssertFalse(ok(0, secret: true)); XCTAssertTrue(ok(0)); XCTAssertFalse(ok(0)); XCTAssertFalse(ok(2)); XCTAssertNil(r.gate.still(s, p)); XCTAssertNotNil(r.gate.still(snap(mc, "Minecraft 26.1 - Multiplayer (LAN)"), p)); XCTAssertNotNil(r.gate.still(snap(Apps.notes, own), p))
        r.stop.stop(); XCTAssertFalse(ok(1)); XCTAssertNotNil(r.gate.still(s, p))
        let q = Rig(); guard case .success(let c) = try await begin(q, "draw 10,10 20,20", snap(app("com.x.paint", "Paint"), "Untitled"), req("draw a line")) else { return XCTFail() }
        if case .success = q.gate.leave(for: 0, under: [b(1, "Share")], isSecret: false, c) { XCTFail("a line never starts on a button") }
        q.clock.move(300); if case .success = q.gate.leave(for: 0, under: [], isSecret: false, c) { XCTFail("too late") }
    }
    /// An ordinary app with a button in the middle: a card for "play" is no yes to pressing Buy.
    func testAClickOrTheSpaceBarNeverPressesAControl() async throws {
        let r = Rig(), x = try await begin(r, "click left; press left 1s; tap space; hold w 1s; tap e", snap(app("com.x.y", "Solo Racer"), "Race"), req("play this")); guard case .success(let p) = x else { return XCTFail() }
        XCTAssertTrue(r.presenter.cards[0].rows.contains { $0.label == "Mouse" }, "the card says that it clicks")
        func ok(_ i: Int, _ e: [ScreenElement]) -> Bool { if case .success = r.gate.leave(for: i, under: e, isSecret: false, p) { return true }; return false }
        for i in 0...2 { for e in [b(1, "Buy"), b(1, "Next"), b(1, "", "AXLink"), b(1, "Name", "AXTextField")] { XCTAssertFalse(ok(i, [e]), "\(i) \(e.role)") } }
        XCTAssertFalse(ok(0, [b(1, "Delete everything", "AXStaticText")]))
        for i in 0...2 { XCTAssertTrue(ok(i, [])) }; XCTAssertTrue(ok(3, [b(1, "Next")])); XCTAssertTrue(ok(4, [b(1, "Next")]))
    }
    /// The other loop presses by colour. In a game with other people that is a bot as well.
    func testTheFastLoopDoesNotPlayThereEither() async throws {
        let plan = try ReflexPlan("20s; 5 presses; when red then click"), area = CGRect(x: 0, y: 0, width: 400, height: 300)
        for (a, w) in [(app("com.roblox.RobloxPlayer", "Roblox"), "Roblox"), (app("com.valvesoftware.dota2", "Dota 2"), "Dota 2"), (mc, "Minecraft 26.1 - Multiplayer (3rd-party Server)")] {
            let r = Rig(), s = snap(a, w), x = await r.gate.begin(plan, app: a, snapshot: s, window: 3, areas: [area], request: req("play this")); if case .success = x { XCTFail(w) }; XCTAssertEqual(r.presenter.cards.count, 0)
        }
        let r = Rig(), s = snap(mc, own); guard case .success(let p) = await r.gate.begin(plan, app: mc, snapshot: s, window: 3, areas: [area], request: req("play this")) else { return XCTFail() }
        XCTAssertNil(r.gate.still(s, p)); XCTAssertNotNil(r.gate.still(snap(mc, "Minecraft 26.1 - Multiplayer (LAN)"), p))
    }
    func testAskingForAnOnlineGame() {
        for t in ["play World of Warcraft for me", "farm gold in WoW", "joue à Fortnite pour moi", "win this League of Legends game"] { XCTAssertNotNil(WorldPlace.forbidden(in: t), t) }
        for t in ["how do I play World of Warcraft", "open World of Warcraft", "play the Fortnite trailer", "find a Valorant guide", "play chess", "wow, play some jazz music", "who will win the Rocket League final", "play Minecraft",
                  "text Tom do you want to play Fortnite tonight", "remind me to play Roblox at 5", "add play Valorant with Tom to my calendar", "reply that I can't play Among Us today", "envoie à Tom : on va jouer à Fortnite ?", "rappelle-moi de jouer à Roblox", "dis à Marc que je joue à Valorant ce soir"] { XCTAssertNil(WorldPlace.forbidden(in: t), t) }
    }
}
