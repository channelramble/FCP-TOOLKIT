import Foundation

/// The Claude accounts an edit can be asked with.
///
/// Claude Code is signed in to one account at a time, and all it knows of that one is in the folder it keeps its things in. `CLAUDE_CONFIG_DIR`
/// gives it another folder, and another account with it. So each one that is added here has a folder of its own, and Claude Code's own stays as
/// the Terminal and everything else on this Mac knows it.
///
/// The sign-in itself is in the Keychain, under a name made from the path of that folder, letter by letter (2.1.358). So such a folder never
/// moves, and its path is kept as it was when it was made.
///
/// Accounts can also be on another computer. Then the Claude Code there is asked, through SSH, and the sign-ins stay where they are: one that is
/// used in two places is renewed by one of them, and the other is out.
///
/// Nothing in here goes from one account to another by itself, not when one is used up either. Whose plan it is, the editor says.
extension EditJudge {
    struct Account: Hashable {
        /// The computer it is on, as ssh knows it: "studio", "me@100.64.0.7". Nil is this Mac.
        var computer: String?
        /// The folder Claude Code keeps it in. Nil is Claude Code's own there.
        var folder: String?

        /// The one Claude Code on this Mac is signed in to by itself. Everybody begins with it.
        static let own = Account()

        /// Whether it was added in the window, and can be taken away there. Nobody else's folder is ever deleted, whatever the settings say.
        var isAdded: Bool { computer == nil && folder.map { URL(fileURLWithPath: $0).deletingLastPathComponent().lastPathComponent == EditJudge.shelf && EditJudge.added.contains($0) } == true }
    }

    /// An account, and what was found out about it.
    struct Login: Equatable {
        var account: Account
        /// Who is signed in. It is shown in the window and nowhere else: not in a report, not in the log and not in a message.
        var address: String?
        /// "Max 5x"
        var plan: String?
        /// One address can be at home in several.
        var organization: String?
        var standing: Standing

        /// Whether the two are one and the same, only signed in twice.
        func isTwin(of other: Login) -> Bool { address != nil && address == other.address && organization == other.organization && account.computer == other.account.computer }
    }

    // MARK: Which one is asked

    /// The one that is asked, by every edit and every review of captions.
    static var account: Account {
        get {
            let kept = UserDefaults.standard.dictionary(forKey: "edit.account") as? [String: String] ?? [:], there = kept["computer"]
            return there == nil || there == computer ? Account(computer: there, folder: kept["folder"]) : .own
        }
        set {
            let kept = ["computer": newValue.computer, "folder": newValue.folder].compactMapValues { $0 }
            UserDefaults.standard.set(kept.isEmpty ? nil : kept, forKey: "edit.account")
        }
    }

    /// Another computer with accounts. Without it, one that was chosen there cannot be asked any more.
    static var computer: String? {
        get { UserDefaults.standard.string(forKey: "edit.computer").flatMap { isComputer($0) ? $0 : nil } }
        set {
            let isOther = newValue != computer, wasThere = account.computer != nil
            UserDefaults.standard.set(newValue, forKey: "edit.computer")
            guard isOther else { return }
            forgetThere()
            if wasThere { account = .own }
        }
    }

    /// Whether it can be the name of a computer. One that begins with a dash would be an option for ssh.
    static func isComputer(_ name: String) -> Bool { name.wholeMatch(of: #/(ssh:\/\/)?[\p{L}\p{N}_][\p{L}\p{N}._@:%\[\]\-]*/#) != nil }

    /// As the window names it: "studio", and "100.64.0.7" for "ssh://me@100.64.0.7:2222".
    static func short(_ computer: String) -> String {
        let name = computer.split(separator: "@").last.map(String.init) ?? computer
        return computer.hasPrefix("ssh://") ? name.replacing(#/^ssh:\/\/|:\d+$/#) { _ in "" } : name
    }

    // MARK: On this Mac

    private static let shelf = "Claude accounts"

    /// The folders of those that were added here.
    fileprivate(set) static var added: [String] {
        get { (UserDefaults.standard.stringArray(forKey: "edit.accounts") ?? []).filter { FileManager.default.fileExists(atPath: $0) } }
        set { UserDefaults.standard.set(newValue.isEmpty ? nil : newValue, forKey: "edit.accounts") }
    }

    /// And of all that this Mac has beside Claude Code's own. Whoever keeps several for the Terminal has them in folders like `~/.claude-work`,
    /// each with this file in it.
    static func others(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Account] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []).filter { $0.hasPrefix(".claude-") }.sorted()
        let own = names.map { home.path + "/" + $0 }.filter { FileManager.default.fileExists(atPath: $0 + "/.claude.json") }
        return (added + own).map { Account(folder: $0) }
    }

    /// Has Claude Code sign in to one more account, in the browser. Gives what there is to say when that was no use: then everything is as it was.
    static func add(within seconds: Double? = nil) async throws -> String? {
        guard let tool = toolHere(.claude) else { return Trouble(mind: .claude, kind: .gone).localizedDescription }
        let folder = Toolkit.support.appendingPathComponent(shelf, isDirectory: true).appendingPathComponent(UUID().uuidString.prefix(8).lowercased(), isDirectory: true)
        // With the Keychain out of reach Claude Code puts the sign-in into a file in there.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var isIn = false
        defer { if !isIn { try? FileManager.default.removeItem(at: folder) } }
        let account = Account(folder: folder.path), said = try await carryOut(.signIn, .claude, as: account, within: seconds ?? 600 * pace)
        guard let told = await words(tool, ["auth", "status"], as: account), told.lowercased().filter({ !$0.isWhitespace }).contains("\"loggedin\":true") else {
            return "Nobody was signed in." + (said.isEmpty ? "" : " Claude Code says: “\(said)”")
        }
        if let again = await takeBack(login(account, told, standing(.claude, told, tool: tool, version: nil, as: account))) { return again }
        isIn = true
        added.append(folder.path)
        self.account = account
        return nil
    }

    /// The page in the browser is still signed in to the first one, which happens to everybody at least once. Nothing is won by having that one
    /// twice, so it is signed out again. Gives what there is to say then, and nil when it is another one.
    static func takeBack(_ new: Login) async -> String? {
        guard new.account.folder != nil, new.account.computer == nil, let twin = logins.first(where: { $0.account != new.account && new.isTwin(of: $0) }), let tool = toolHere(.claude) else { return nil }
        _ = await words(tool, ["auth", "logout"], as: new.account)
        return "That was \(twin.address ?? "the same account") again, which is here already. In the browser, switch to the other account before you approve it."
    }

    /// Signs one out that was added here, and forgets it. Claude Code's own account and folders somebody made by hand are left alone.
    static func leave(_ account: Account) async {
        guard account.isAdded, let folder = account.folder else { return }
        if let tool = toolHere(.claude) { _ = await words(tool, ["auth", "logout"], as: account) }
        try? FileManager.default.removeItem(atPath: folder)
        added.removeAll { $0 == folder }
        if self.account == account { self.account = .own }
    }

    // MARK: What is found out about them

    /// What Claude Code says about an account, in the words of `auth status`.
    static func login(_ account: Account, _ told: String, _ standing: Standing) -> Login {
        func said(_ name: String) -> String? {
            told.range(of: "(?<=\"\(name)\")\\s*:\\s*\"[^\"]+(?=\")", options: .regularExpression).map { String(told[$0].drop { $0 != "\"" }.dropFirst()) }
        }
        // "max_5x", and only "max" from an older one.
        let plan = (said("planTier") ?? said("subscriptionType")).map { $0.replacingOccurrences(of: "_", with: " ") }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return Login(account: account, address: said("email"), plan: standing.isMetered ? "API key" : plan, organization: said("orgId"), standing: standing)
    }

    /// The accounts on this Mac, Claude Code's own first. One that does not start or is too old is that for all of them.
    static func lookHere(_ tools: [URL]) async -> [Login] {
        let (standing, told) = await look(at: .claude, tools), own = login(.own, told, standing), others = others()
        if standing.trouble?.kind == .start || standing.trouble?.kind == .update { return [own] + others.map { Login(account: $0, standing: standing) } }
        return await withTaskGroup(of: (Int, Login).self) { group in
            for (index, account) in others.enumerated() {
                group.addTask {
                    let told = await words(standing.tool, ["auth", "status"], as: account) ?? ""
                    return (index, login(account, told, self.standing(.claude, told, tool: standing.tool, version: standing.version, as: account)))
                }
            }
            let found = await group.reduce(into: [(Int, Login)]()) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
            // One that was made by hand can be the very account that Claude Code has too. The one that is asked is there in any case.
            return found.reduce(into: [own]) { all, one in if one.account.isAdded || one.account == self.account || !all.contains(where: one.isTwin) { all.append(one) } }
        }
    }

    // MARK: On another computer

    /// ssh, which knows the names, the keys and Tailscale. A check puts something else in its place.
    static var ssh: URL { UserDefaults.standard.string(forKey: "sshTool").map(URL.init(fileURLWithPath:)) ?? URL(fileURLWithPath: "/usr/bin/ssh") }

    /// How the other computer is called. Nobody is there to type a password or to look at a fingerprint. One that has another key than the last
    /// time is not trusted, and a new one is, as whoever types its name would say yes to it.
    static func arguments(for computer: String) -> [String] {
        ["BatchMode=yes", "ConnectTimeout=4", "ServerAliveInterval=15", "ServerAliveCountMax=4", "StrictHostKeyChecking=accept-new", "LogLevel=ERROR", "ControlMaster=no",
         "ClearAllForwardings=yes", "ForwardAgent=no", "PermitLocalCommand=no", "RemoteCommand=none"].reduce(into: ["-T"]) { $0 += ["-o", $1] }
            + ["--", computer, #"exec /bin/sh -c 'IFS= read -r s; eval "$(printf %s "$s" | base64 --decode)"'"#]
    }

    /// What goes through ssh: the script in one line, then what is wanted, line by line, and at the end the text.
    ///
    /// The script is not on the command line, where every shell would read it in its own way. A computer that lets this Mac in for nothing else
    /// can leave it out and run a copy of its own, because it is always the first line.
    static func request(_ lines: [String], _ text: String = "") -> Data {
        Data((([Data(there.utf8).base64EncodedString()] + lines).joined(separator: "\n") + "\n" + text).utf8)
    }

    /// Before this line there can be anything: some computers greet whoever comes in.
    static let begins = "fcp-toolkit 1"

    /// Runs on the other computer and leaves nothing there. It lists the accounts, or puts a question to one of them exactly as it is done here.
    ///
    /// Whoever wanted to know may be gone before there is an answer: the edit was stopped, or the Mac has gone to sleep. Then Claude is stopped
    /// there too, or it would think on for nobody and use up the plan.
    static let there = #"""
    folders() {
        echo
        old=$IFS; IFS="
    "
        for one in ${FCP_TOOLKIT_FOLDERS:-$HOME/.claude-*}; do [ -f "${one%/}/.claude.json" ] && printf "%s\n" "${one%/}"; done
        IFS=$old
    }
    use() {
        [ -n "$1" ] || return 0
        unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY
        CLAUDE_CONFIG_DIR=$1; export CLAUDE_CONFIG_DIR
    }
    main() {
        IFS= read -r want || exit 64
        umask 077
        unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT
        PATH="$HOME/.local/bin:$HOME/.claude/local:$HOME/.npm-global/bin:$HOME/.bun/bin:$HOME/.volta/bin:/opt/homebrew/bin:/usr/local/bin:$HOME/bin:${PATH:-/usr/bin:/bin}"
        for one in "$HOME"/.nvm/versions/node/*/bin; do PATH="$PATH:$one"; done
        export PATH
        echo "fcp-toolkit 1"
        claude=$(command -v claude) || { echo "none"; exit 127; }
        d=$(mktemp -d "${TMPDIR:-/tmp}/fcp-toolkit-XXXXXX") || exit 73
        trap "rm -rf \"$d\"" EXIT
        trap "exit 1" HUP INT TERM
        case $want in
        accounts)
            folders > "$d/list"
            n=0
            while IFS= read -r one; do
                n=$((n + 1))
                ( use "$one"; "$claude" auth status > "$d/$n" 2>/dev/null < /dev/null ) &
            done < "$d/list"
            echo "version $("$claude" --version 2>/dev/null < /dev/null | head -n 1)"
            wait
            n=0
            while IFS= read -r one; do
                n=$((n + 1))
                echo "account $one"
                cat "$d/$n"
                echo
            done < "$d/list"
            [ "$(uname)" != Darwin ] || security show-keychain-info > /dev/null 2>&1 || [ $? -ne 36 ] || echo "closed"
            echo "end"
            ;;
        ask)
            IFS= read -r one; IFS= read -r model; IFS= read -r effort; IFS= read -r settings; IFS= read -r form; IFS= read -r rules
            folders | grep -Fqx -e "$one" || { echo "no such account" >&2; exit 65; }
            case $model$effort in -* | *[!A-Za-z0-9._-]*) exit 64 ;; esac
            case $settings in "") ;; user) CLAUDE_CODE_SAFE_MODE=1; export CLAUDE_CODE_SAFE_MODE ;; *) exit 64 ;; esac
            cat > "$d/question.txt"
            printf %s "$rules" | base64 --decode > "$d/rules.txt" || exit 64
            form=$(printf %s "$form" | base64 --decode) || exit 64
            mkdir "$d/room" && cd "$d/room" || exit 73
            set -- -p --output-format json --json-schema "$form" --system-prompt-file "$d/rules.txt" --tools "" --no-session-persistence --setting-sources "$settings" --disable-slash-commands --strict-mcp-config --effort "$effort"
            [ -z "$model" ] || set -- "$@" --model "$model"
            ( use "$one"; exec "$claude" "$@" ) < "$d/question.txt" &
            asked=$!
            (
                while sleep 2; do
                    now=$(ps -o ppid= -p $$ | tr -d " ")
                    [ -z "$now" ] || [ "$now" = "$PPID" ] || { kill "$asked"; sleep 3; kill -9 "$asked"; exit; }
                done
            ) < /dev/null > /dev/null 2>&1 &
            watch=$!
            wait "$asked"
            status=$?
            kill "$watch" 2>/dev/null
            exit "$status"
            ;;
        *) exit 64 ;;
        esac
    }
    main
    """#

    /// What keeps another computer from answering: ssh itself (its words are those of 10.5), or that there is no Claude Code. Nil when the
    /// matter is with Claude Code there.
    static func trouble(on computer: String, _ status: Int32, _ said: String) -> Trouble? {
        let plain = said.lowercased()
        func trouble(_ kind: Trouble.Kind) -> Trouble { Trouble(mind: .claude, kind: kind, computer: computer) }
        switch status {
        case 127: return trouble(.gone)
        case 65: return trouble(.sign(app: nil))
        case 255 where ["host key verification failed", "identification has changed"].contains(where: plain.contains): return trouble(.strange)
        case 255 where ["permission denied", "too many authentication failures", "no supported authentication", "no more authentication methods"].contains(where: plain.contains): return trouble(.shut)
        case 255: return trouble(.away)
        default: return nil
        }
    }

    /// The accounts in what the script says. Nil when it did not come to its end. Those nobody is signed in to are of no use from here, and one
    /// that is there twice is named once.
    ///
    /// A Mac keeps its Keychain closed to whoever comes in through SSH, and Claude Code says then that nobody is signed in (2.1.358). Signing in
    /// from there helps: with the Keychain closed it puts the sign-in into a file, which the next one who comes in can read.
    static func logins(in said: String, on computer: String) -> [Login]? {
        let lines = said.components(separatedBy: "\n").drop { $0 != begins }.dropFirst()
        guard let end = lines.lastIndex(of: "end") else { return nil }
        let isClosed = lines[..<end].last == "closed"
        let version = lines.first { $0.hasPrefix("version ") }.flatMap { version(in: String($0.dropFirst(8))) }, isOld = isOld(.claude, version)
        var found = [(folder: String, told: String)]()
        for line in lines[..<end] {
            if line.hasPrefix("account ") { found.append((String(line.dropFirst(8)), "")) } else if !found.isEmpty { found[found.count - 1].told += line + "\n" }
        }
        let all = found.map { folder, told in
            let account = Account(computer: computer, folder: folder.isEmpty ? nil : folder)
            var standing = standing(.claude, told, tool: ssh, version: version, as: account)
            if isOld { standing.trouble = Trouble(mind: .claude, kind: .update, computer: computer) }
            else if isClosed, standing.trouble != nil { standing.trouble?.kind = .closed }
            return login(account, told, standing)
        }
        let isIn = all.filter { if case .sign = $0.standing.trouble?.kind { return false }; return $0.standing.trouble?.kind != .closed }
        return isIn.isEmpty ? Array(all.prefix(1)) : isIn.reduce(into: []) { few, one in if !few.contains(where: one.isTwin) { few.append(one) } }
    }

    /// Asks the other computer which accounts it has. It answers in half a second over Tailscale, and one that is away in four.
    static func lookThere(_ computer: String) async -> (logins: [Login], trouble: Trouble?) {
        let away = Trouble(mind: .claude, kind: .away, computer: computer)
        return await withFolder { room in
            let input = room.appendingPathComponent("in.txt"), output = room.appendingPathComponent("out.txt"), errors = room.appendingPathComponent("errors.txt")
            guard (try? request(["accounts"]).write(to: input)) != nil,
                  let status = try? await launch(ssh, arguments(for: computer), in: room, input: input, output: output, errors: errors, within: 30) else { return ([], away) }
            if let trouble = trouble(on: computer, status, text(of: errors)) { return ([], trouble) }
            // It let this Mac in and did not know what to do with the rest, as one with Windows does not.
            guard let found = logins(in: text(of: output), on: computer), let first = found.first else { return ([], Trouble(mind: .claude, kind: .start, computer: computer)) }
            // Nobody is signed in there, or all of them are held up by the same thing.
            return found.allSatisfy({ $0.standing.trouble != nil }) ? ([], first.standing.trouble) : (found, nil)
        }
    }
}
