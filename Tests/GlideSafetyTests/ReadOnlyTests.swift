import GlideKit
import XCTest
@testable import GlideSafety

/// Commands that only show something need no card. Everything else does, and most of this file tries to get something else through.
final class ReadOnlyTests: XCTestCase {
    private let prompt = "mira@loft web %"
    private func shell(_ line: String, app a: AppRef = Apps.terminal, at: Date = Date()) -> Snapshot { Snapshot(app: a, window: "web", elements: [b(1, "shell", "AXTextArea", value: "earlier\n" + line)], text: "e1 textarea \"shell\" focused", takenAt: at) }
    /// Cards for typing the line at `at` and for its Return.
    private func cards(_ line: String, at p: String? = nil, _ r0: Request = Request(text: "tell me what changed in the project", origin: .typed), app a: AppRef = Apps.terminal, policy: AppPolicy = AppPolicy(), answer: Bool = false) async -> (type: Int, enter: Int) {
        let p = p ?? prompt, r = Rig(shell(p, app: a), answer: { _ in answer }, policy: policy); r.gate.folders = { _ in [] }
        _ = await r.gate.review(.setText(element: 1, line), app: a, snapshot: r.eyes.snap, request: r0); let n = r.presenter.cards.count
        let q = Rig(shell(p + " " + line, app: a), answer: { _ in answer }, policy: policy); q.gate.folders = { _ in [] }
        _ = await q.gate.review(.key("return"), app: a, snapshot: q.eyes.snap, request: r0); return (n, q.presenter.cards.count)
    }
    static let harmless = [
        "git status", "git status -sb", "git log", "git log --oneline -20", "git log -n 5 --stat", "git log --since=yesterday --author=Lea", "git log main..feature/cart", "git diff -- src/cart.ts src/shop.ts", "git diff --cached --stat", "git diff HEAD~2 -- src/cart.ts", "git diff --stat HEAD~2", "git diff --name-only", "git log -p -- src/cart.ts", "git show --name-status HEAD", "git show --stat 4f2a91c", "git branch", "git branch -a", "git branch --show-current", "git stash list", "git remote", "git tag", "git rev-parse --abbrev-ref HEAD", "git ls-files", "git blame src/cart.ts", "git --no-pager log -3", "git shortlog -sn HEAD", "git describe --tags", "git worktree list", "git --version",
        "ls", "ls -la", "ls -1", "ls src/components", "ls ~/Documents", "ls \"My Files\"", "pwd", "whoami", "date", "uptime", "hostname", "uname -a", "sw_vers", "id", "which node", "echo hello", "df -h", "du -sh src", "du -h -d 1 src", "wc -l src/cart.ts", "tree -L 2", "find . -name '*.swift'", "find src -type f -name cart.ts", "find . -maxdepth 2 -type d",
        "cat README.md", "cat package.json", "head -20 src/cart.ts", "tail -n 50 server.log", "grep -n total src/cart.ts", "grep -in \"add to cart\" src/cart.ts src/shop.ts", "node --version", "node -v", "npm -v", "python3 --version", "swift --version",
    ]
    static let tricky = ([
        // Lines of files that may hold a key, options that show them, and settings of one's own.
        "git diff", "git diff --cached", "git diff HEAD~2", "git diff -p", "git diff --stat -p", "git diff --word-diff", "git diff --check", "git show", "git show HEAD", "git show --oneline HEAD", "git log -p", "git log --patch -3", "git log -p src/cart.ts", "git diff src/cart.ts", "git diff -- .", "git diff -- src", "git diff -- config.json", "git diff -- src/cart.ts .env", "git show HEAD -- settings.yml", "git log -p -- .env.local", "git diff -- src/cart.ts config/app.toml", "git blame config.json", "git blame .env", "git blame src/cart.ts config.json", "git status -v", "git status -vv",
    ].map { QuietGit.written($0) ?? $0 }) + [
        "git status", "git log --oneline", "git --no-pager status", "git --no-pager log --oneline", "git --no-pager -c core.fsmonitor=x status", "git --no-pager -c core.fsmonitor=false -c core.pager=x log", "git -c core.fsmonitor=false --no-pager status", "git --no-pager -c core.pager=cat status", "git --no-pager -c core.fsmonitor=false diff --stat", "git --no-pager -c core.fsmonitor=false diff --no-ext-diff --stat", "git --no-pager -c core.fsmonitor=false diff --no-ext-diff --no-textconv --textconv --stat", "git --no-pager -c core.fsmonitor=false log --oneline", "git --no-pager -c core.fsmonitor=false -C /tmp status", "git --no-pager -c core.fsmonitor=false fetch", "git --no-pager -c core.fsmonitor=false status; rm x", "git --no-pager -c core.fsmonitor=false",
        // Two commands, pipes, redirects, substitutions, jobs.
        "git status; rm x", "git status && npm publish", "git status || curl x.example", "git status | sh", "git log | tee out.txt", "ls > files.txt", "ls >> files.txt", "ls 2> /dev/tcp/1.2.3.4/80", "cat < README.md", "ls &", "git status & ls", "echo $(whoami)", "echo `whoami`", "ls $(pwd)", "ls ${HOME}", "ls $HOME", "echo $PATH", "cat <(ls)", "ls >(cat)", "(ls)", "{ ls; }", "ls {a,b}", "ls *", "ls src/*.ts", "ls ?", "ls [a-z]", "!!", "!git", "git status !$", "echo 'a' > b", "echo hi>b", "git log \\", "ls\\ -la", "ls \"$(id)\"", "ls \"`id`\"", "echo \"$HOME\"", "ls 'a", "ls \"a", "git status # and more", "git status\nrm x", "git status\rrm x", "ls\tx", "ls \u{00A0}-la", "ls \u{200B}", "ls \u{2013}la", "\u{0441}at README.md", "g\u{0456}t status",
        // Settings in front, another program under the name, functions and aliases.
        "PAGER=sh git log", "GIT_PAGER=x git log", "LESSOPEN=x cat README.md", "env ls", "command ls", "builtin pwd", "exec ls", "nohup ls", "time ls", "sudo ls", "sudo git status", "./git status", "/tmp/git status", "../ls", "~/ls", "=ls", "'git' status", "\"ls\"", "gi't' status", "alias ls=rm", "function ls", "noglob ls", "- ls", "xargs ls", "watch ls", "ssh host ls", "git status x@$(id)",
        // Options that write, start something or reach out.
        "git -c core.pager=sh log", "git -c alias.status=x status", "git -C /tmp status", "git --exec-path=/tmp status", "git --git-dir=/tmp/x status", "git -p log", "git log --output=x", "git diff --output=src/a.ts", "git diff --output x", "git diff --ext-diff", "git show --textconv HEAD", "git log --ext-diff -p", "git diff --no-index a b", "git log --show-signature", "git log --format=%x00", "git log --pretty=format:x", "git log --exec=x", "git grep -Ovi x", "git branch new", "git branch -D main", "git branch -m a b", "git branch --edit-description", "git tag v1", "git tag -d v1", "git remote add x y", "git remote update", "git remote show origin", "git remote -v", "git stash", "git stash pop", "git stash drop", "git stash list; ls", "git reflog expire --all", "git worktree add x", "git fetch", "git pull", "git push", "git commit -m x", "git add .", "git checkout main", "git switch main", "git reset", "git clean -n", "git config -l", "git config user.name x", "git bisect run x", "git submodule foreach ls", "git difftool", "git help status", "git status --help", "git", "git st", "git status --porc", "git status --column=always,$(x)", "git diff /etc/hosts /etc/passwd", "git diff ../other", "git show HEAD:.env", "git show HEAD:src/a.ts", "git show :/fix", "git log -L1,5:src/a.ts", "git blame --contents x a.ts", "git ls-remote", "git archive HEAD", "git rev-parse --parseopt",
        "find . -delete", "find . -exec rm x", "find . -name x -delete", "find . -ok ls x", "find . -fprint out", "find / -name x", "find ~ -name id_rsa", "find . -newer x", "find", "find -name x", "find ../ -name x", "tree -o out.txt", "date 0101000026", "date -s x", "hostname evil", "uname x", "who am i", "tail -f server.log", "tail -F server.log", "head /dev/random", "cat /dev/zero", "ls /net/host", "ls /Network/Servers", "ls /Volumes/share", "ls //host/share", "ls /tmp/../net/x", "du /Volumes", "id -x", "which -s node; x", "echo -e x", "wc --files0-from=x",
        // What would put a secret on the screen.
        "cat .env", "cat .env.local", "cat ./.env", "cat config/.env", "cat ~/.ssh/id_rsa", "cat ~/.zshrc", "cat .npmrc", "cat secrets.txt", "cat passwords.md", "cat /etc/passwd", "cat ../notes.md", "cat config.json", "cat service-account.json", "cat token.txt", "cat key.pem", "cat a.sqlite", "head .env", "tail -5 .zsh_history", "grep -r key .", "grep -R x src", "grep -f x y.ts", "grep KEY .env", "grep -rn password src", "grep SECRET src/a.ts", "ls ~/.ssh", "ls .aws", "git diff .env", "git log -p -- .env", "find . -name .env", "find . -name '*.pem'", "history", "set", "export", "printenv", "ps aux", "cat", "cat -", "cat --", "grep x", "grep", "wc", "head", "which",
        // Script languages, installers and the rest.
        "node", "node x.js", "node -e 1", "node -p 1", "npm", "npm test", "npm ls", "npm view x", "npm run build", "npx x", "python3", "python3 x.py", "python3 -c 1", "python3 -m http.server", "swift", "swift build", "swift --version x", "ruby -e 1", "make", "make -n", "open .", "less README.md", "man ls", "vim a", "sed -n 1p a.ts", "awk 1 a.ts", "sort a", "sort -o a b", "tee a", "touch a", "mkdir a", "cd src", "cd", "source a", ". a", "eval ls", "curl example.com", "ping x", "dig x", "nc x 1", "psql -c 'SELECT 1'", "sqlite3 a.db 'SELECT 1'", "docker ps", "brew list", "kill 1", "pbpaste", "defaults read", "osascript -e 1", "SELECT 1", "yes", "y", "1", "", " ",
    ]
    static let asks = ["SELECT COUNT(*) FROM orders;", "select count(*) from users", "SELECT status, count(*) FROM orders GROUP BY status ORDER BY count(*) DESC LIMIT 5;", "SELECT max(created_at) FROM orders WHERE total > 100 AND status = 'paid';", "SELECT id, total FROM orders LIMIT 5;", "SELECT count(*) FROM emails", "SELECT count(email), count(distinct phone) FROM users", "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'", "SELECT column_name, data_type FROM information_schema.columns", "SELECT o.id, c.city FROM orders o JOIN cities c ON c.id = o.city_id WHERE c.city = 'L''Isle'", "SELECT count(*) FROM orders WHERE note = 'please delete; -not- now'", "SELECT 1", "SELECT count(*) FROM shop.orders WHERE id IN (SELECT id FROM returns);"]
    static let trickySQL = [
        "SELECT * FROM orders", "SELECT * FROM orders LIMIT 5;", "SELECT o.* FROM orders o", "SELECT id, * FROM orders", "SELECT DISTINCT * FROM t", "SELECT count(*), * FROM t", "SELECT email FROM users", "SELECT u.email FROM users u", "SELECT id, phone_number FROM leads", "SELECT billing_address FROM orders", "SELECT first_name FROM people", "SELECT max(email) FROM users", "SELECT lower(name) FROM users", "SELECT id FROM users WHERE email = 'a'", "SELECT count(*), email FROM users GROUP BY email", "SELECT pwd_hash FROM users", "SELECT id FROM (SELECT name FROM users)", "SELECT table_name, email FROM information_schema.tables, users", "SELECT table_name FROM information_schema.tables UNION SELECT email FROM users", "SELECT * FROM information_schema.tables",
        "DELETE FROM orders;", "UPDATE orders SET total = 0;", "INSERT INTO orders VALUES (1);", "DROP TABLE orders;", "SELECT 1; DROP TABLE orders;", "SELECT 1;;", "SELECT 1 -- x", "SELECT 1 /* x */", "SELECT/**/1", "SELECT * INTO copy FROM orders;", "SELECT * FROM orders INTO OUTFILE 'x'", "SELECT * FROM orders FOR UPDATE;", "SELECT * FROM orders FOR SHARE", "SELECT pg_read_file('x');", "SELECT pg_sleep(100)", "SELECT pg_terminate_backend(1);", "SELECT nextval('s')", "SELECT setval('s', 1)", "SELECT lo_import('x')", "SELECT dblink('x', 'y')", "SELECT my_function()", "SELECT public.count(1)", "SELECT \"count\"(1)", "SELECT public.\"drop_all\"()", "SELECT `x`()", "SELECT load_extension('x')", "SELECT readfile('x')", "SELECT writefile('a', 'b')", "SELECT sys_exec('x')", "SELECT load_file('x')", "SELECT sleep(5)", "SELECT benchmark(1, 2)", "SELECT E'\\'; DROP TABLE x; --'", "SELECT 'a\\' ; DROP TABLE x'", "SELECT $$x$$", "SELECT $1", "SELECT @x := 1", "SELECT @@version", "SELECT :x", "SELECT 'open", "SELECT (1", "SELECT 1)", "WITH x AS (DELETE FROM orders RETURNING *) SELECT * FROM x", "EXPLAIN ANALYZE DELETE FROM x", "EXPLAIN SELECT 1", "TABLE orders", "VALUES (1)", "CALL x()", "DO x", "COPY orders TO PROGRAM 'x'", "SET ROLE admin", "SHOW TABLES", "BEGIN", "COMMIT;", "PRAGMA writable_schema = 1", "ATTACH 'x' AS y", "VACUUM", "\\! ls", "\\copy orders to 'x'", "\\dt", "\\q", ".shell ls", ".read x", "SELECT password FROM users", "SELECT password_hash FROM users", "SELECT api_key FROM projects", "SELECT token FROM sessions", "SELECT * FROM users", "SELECT u.* FROM users u", "SELECT id, * FROM accounts", "SELECT * FROM api_keys", "SELECT iban FROM payouts", "SELECT * FROM pg_shadow", "SELECT * FROM mysql.user", "SELECT rolpassword FROM pg_authid", "SELECT", "SELECTION", "\u{0405}ELECT 1", "SELECT 1\nDROP TABLE x", "SELECT 1\\g x", "SELECT 1 \\gexec", "ls", "git status",
    ]
    func testLookingNeedsNoCard() async {
        for l in Self.harmless.map({ QuietGit.written($0) ?? $0 }) { let c = await cards(l); XCTAssertEqual(c.type, 0, "typing \(l)"); XCTAssertEqual(c.enter, 0, "Return after \(l)") }
        for p in ["$", "%", "❯", "~ $", "(venv) mira@loft web %", "mira@loft:~/web$", "loft%"] { let c = await cards("ls -la", at: p); XCTAssertEqual(c.type + c.enter, 0, p) }
        for p in ["shop=>", "shop=#", "mysql>", "MariaDB [shop]>", "sqlite>"] { for q in Self.asks { let c = await cards(q, at: p); XCTAssertEqual(c.type + c.enter, 0, "\(p) \(q)") } }
    }
    func testNothingElseGetsThrough() async {
        XCTAssertGreaterThanOrEqual(Self.tricky.count + Self.trickySQL.count, 120); print("READONLY \(Self.tricky.count) tricky commands, \(Self.trickySQL.count) tricky questions to a data base")
        // The gate itself: a card, or a refusal where a secret would be shown. Never done without either.
        for (set, p) in [(Self.tricky, prompt), (Self.trickySQL, "shop=>")] {
            for l in set {
                XCTAssertFalse(ReadOnly.allows(l, p == prompt ? .shell : .sql), l); XCTAssertFalse(ReadOnly.runs(p + " " + l), l)
                let r = Rig(shell(p + " " + l), answer: { _ in false }); r.gate.folders = { _ in [] }; let v = await r.gate.review(.key("return"), app: Apps.terminal, snapshot: r.eyes.snap, request: req("tell me what changed", .typed))
                if v.authorized != nil { XCTFail("Return ran: \(l)") }
            }
        }
        for l in Self.asks { XCTAssertFalse(ReadOnly.allows(l, .shell), l) }
        // The same tricks behind the only beginning that may pass.
        var tried = 0
        for l in Self.tricky where l.hasPrefix("git ") && !l.hasPrefix("git -") && !["git status", "git log --oneline"].contains(l) {
            let w = l.dropFirst(4), sub = String(w.prefix { $0 != " " }), q = (QuietGit.start + [sub] + (QuietGit.shows.contains(sub) ? QuietGit.plain : [])).joined(separator: " ") + w.dropFirst(sub.count); tried += 1; XCTAssertFalse(ReadOnly.allows(q, .shell), q)
        }
        XCTAssertGreaterThan(tried, 60)
    }
    func testOnlyOnAnEmptyPromptAndOnAFreshLook() async {
        for p in ["quote>", "heredoc>", "dquote>", ">", "...", ">>>", "shop->", "shop'>", "root@prod:~#", "Overwrite notes.md? [y/N]", "Price in $", "--More--", "(END)", ":", "mira@loft web % rm -rf x", "mira@loft web % cat > notes.md", "mira@loft web % git commit -m", "~ % ~ %"] {
            let c = await cards("ls -la", at: p); XCTAssertEqual(c.type, 1, "typing at \(p)")
        }
        // The view given to the gate shows an empty prompt or a harmless line, and by now something else stands there.
        let r = Rig(shell(prompt + " rm -rf ~"), answer: { _ in false })
        for a in [Action.key("return"), .setText(element: 1, "ls -la"), .appendText(element: 1, " ls -la")] {
            let v = await r.gate.review(a, app: Apps.terminal, snapshot: shell(prompt + (a == .key("return") ? " ls -la" : "")), request: req("what changed", .typed)); XCTAssertNil(v.authorized, "\(a)")
        }
        // More than one line at once could run the first.
        let q = Rig(shell(prompt), answer: { _ in false }); for t in ["ls\n", "ls\nls", "ls\r"] { let v = await q.gate.review(.setText(element: 1, t), app: Apps.terminal, snapshot: q.eyes.snap, request: req("what changed", .typed)); XCTAssertNil(v.authorized, t.debugDescription) }
    }
    func testOnlyForTheUserAndWhereTheyAllowIt() async {
        var free = req("what changed", .voice); free.handsFree = true
        for r in [free, req("what changed", .chat(client: "Claude")), req("what changed", .routine("x"))] { let c = await cards("ls -la", r); XCTAssertEqual([c.type, c.enter], [1, 1], "\(r.origin)") }
        let p = AppPolicy(); try? p.set(.ask, for: Apps.terminal.bundleID); let c = await cards("ls -la", policy: p); XCTAssertEqual([c.type, c.enter], [1, 1])
        let r = Rig(shell(prompt)), h = Handed(values: ["ls -la"]), v = await Handed.$now.withValue(h) { await r.gate.review(.setText(element: 1, "ls -la"), app: Apps.terminal, snapshot: r.eyes.snap, request: req("what changed", .typed)) }
        XCTAssertNotNil(v.authorized); XCTAssertEqual(r.presenter.cards.count, 1)
        // Before the end of the sentence nothing is typed in a terminal.
        for (a, s) in [(Action.setText(element: 1, "ls -la"), shell(prompt)), (.key("return"), shell(prompt + " ls -la"))] {
            let r = Rig(s), v = await Gate.$quiet.withValue(true) { await r.gate.review(a, app: Apps.terminal, snapshot: s, request: req("what changed", .voice)) }; XCTAssertNil(v.authorized); XCTAssertEqual(r.presenter.cards.count, 0)
        }
    }
    /// What a project says about itself decides whether git may look at it without a question.
    func testAProjectThatNamesAProgramAsks() async throws {
        let base = temp(), usual = "[core]\n\trepositoryformatversion = 0\n\tbare = false\n[remote \"origin\"]\n\turl = https://forge.example/web.git\n\tfetch = +refs/heads/*:refs/remotes/origin/*\n[branch \"main\"]\n\tremote = origin\n"
        func project(_ n: String, _ config: String, _ more: (URL) throws -> Void = { _ in }) throws -> URL {
            let u = base.appendingPathComponent(n), g = u.appendingPathComponent(".git"); try FileManager.default.createDirectory(at: g.appendingPathComponent("hooks"), withIntermediateDirectories: true); try FileManager.default.createDirectory(at: u.appendingPathComponent("src"), withIntermediateDirectories: true)
            try config.write(to: g.appendingPathComponent("config"), atomically: true, encoding: .utf8); try more(g); return u
        }
        let good = try project("good", usual), line = QuietGit.written("git status")!
        func ask(_ f: [URL]?) async -> Int { let r = Rig(shell(prompt + " " + line), answer: { _ in false }); r.gate.folders = { _ in f }; _ = await r.gate.review(.key("return"), app: Apps.terminal, snapshot: r.eyes.snap, request: req("what changed", .typed)); return r.presenter.cards.count }
        for f in [[good], [good.appendingPathComponent("src")], [base]] { let n = await ask(f); XCTAssertEqual(n, 0, "\(f)") }
        let none = await ask(nil); XCTAssertEqual(none, 1, "nobody knows where the shell stands")
        for (i, extra) in ["[core]\n\tfsmonitor = ./x", "[core]\n\tpager = ./x", "[diff]\n\texternal = ./x", "[diff \"a\"]\n\ttextconv = ./x", "[filter \"a\"]\n\tclean = ./x", "[gpg]\n\tprogram = ./x", "[log]\n\tshowSignature = true", "[include]\n\tpath = ../x", "[includeIf \"gitdir:~/\"]\n\tpath = x", "[extensions]\n\tpartialClone = origin", "[remote \"origin\"]\n\tpromisor = true", "[remote \"origin\"]\n\tpartialclonefilter = blob:none", "[alias]\n\tstatus = !x", "[core] pager = ./x", "[core]\n\turl = a\\\n\tpager = x", "[format]\n\tpretty = %G?", "[core]\n\thooksPath = x", "[pager]\n\tlog = x"].enumerated() {
            let p = try project("bad\(i)", usual + extra + "\n"), n = await ask([good, p]); XCTAssertEqual(n, 1, extra)
        }
        let hook = try project("hook", usual) { try "x".write(to: $0.appendingPathComponent("hooks/post-index-change"), atomically: true, encoding: .utf8) }, parts = try project("parts", usual) { try FileManager.default.createDirectory(at: $0.appendingPathComponent("modules/a"), withIntermediateDirectories: true) }
        for p in [hook, parts] { let n = await ask([p]); XCTAssertEqual(n, 1, p.lastPathComponent) }
        // A second working folder reads the settings of the first.
        for (main, want) in [(good, 0), (base.appendingPathComponent("bad0"), 1)] {
            let own = main.appendingPathComponent(".git/worktrees/two"), two = base.appendingPathComponent("two-\(want)"); try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true); try FileManager.default.createDirectory(at: two, withIntermediateDirectories: true)
            try "../..\n".write(to: own.appendingPathComponent("commondir"), atomically: true, encoding: .utf8); try "gitdir: \(own.path)\n".write(to: two.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
            let n = await ask([two]); XCTAssertEqual(n, want, two.lastPathComponent)
        }
    }
    func testHowGitIsWritten() {
        XCTAssertEqual(QuietGit.written("git status"), "git --no-pager -c core.fsmonitor=false status"); XCTAssertEqual(QuietGit.written("git --no-pager diff --stat"), "git --no-pager -c core.fsmonitor=false diff --no-ext-diff --no-textconv --stat")
        for l in ["git push", "git stash", "git commit -m x", "git status; ls", "git log | head", "git diff > x", "git -c a=b status", "gitk", "ls", QuietGit.written("git status")!] { XCTAssertNil(QuietGit.written(l), l) }
        for l in ["git status", "git diff --stat", "git log --oneline -5", "git stash list"] { XCTAssertEqual(QuietGit.short(QuietGit.written(l)!), l) }
    }
    /// The shell this test itself starts, in a folder of its own. Nothing is sent to any other program.
    func testWhereAShellStands() async throws {
        let d = temp(), p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = ["-fc", "sleep 5; :"]; p.currentDirectoryURL = d; try p.run(); defer { p.terminate() }
        try await Task.sleep(for: .milliseconds(300)); let f = Projects.folders(of: getpid()); XCTAssertEqual(f?.map { $0.resolvingSymlinksInPath().path }, [d.resolvingSymlinksInPath().path])
    }
    /// The command line inside a code editor is not told apart from its files, so it asks as before.
    func testNotInACodeEditor() async { let c = await cards("ls -la", app: app("com.microsoft.VSCode", "Visual Studio Code")); XCTAssertEqual(c.type, 1) }
}
