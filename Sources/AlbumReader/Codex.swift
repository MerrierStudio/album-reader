import Foundation
import Security

enum Guardrails {
    static let disabled = "shell_tool unified_exec shell_snapshot view_image browser_use computer_use image_generation hooks apps plugins memories multi_agent multi_agent_v2 code_mode skill_mcp_dependency_install".split(separator:" ").map(String.init)
    static let config = ["forced_login_method=\"chatgpt\"","analytics.enabled=false","history.persistence=\"none\"","skills.include_instructions=false","skills.bundled.enabled=false","project_doc_max_bytes=0","approval_policy=\"never\"","allow_login_shell=false","memories.generate_memories=false","shell_environment_policy.inherit=\"none\""]
    // Default streaming transport timed out on this Mac. Use the CLI's existing OpenAI
    // authentication over HTTP with no endpoint override or transport retries.
    static let http = ["model_provider=\"album\"","model_providers.album.name=\"OpenAI\"","model_providers.album.wire_api=\"responses\"","model_providers.album.requires_openai_auth=true","model_providers.album.supports_websockets=false","model_providers.album.request_max_retries=0","model_providers.album.stream_max_retries=0"]
    static var common: [String] {
        disabled.flatMap { ["--disable",$0] } + config.flatMap { ["-c",$0] }
    }
    static func allow(_ data: [String:Any]) -> Bool {
        guard data["ordinaryUsageAllowed"] as? Bool == true,
              let rate = data["rateLimits"] as? [String:Any],
              let plan = rate["planType"] as? String,
              ["plus","pro","free","prolite"].contains(plan.lowercased()),
              rate["spendControlReached"] as? Bool != true,
              rate["rateLimitReachedType"] == nil || rate["rateLimitReachedType"] is NSNull,
              let credit = rate["credits"] as? [String:Any],
              credit["hasCredits"] as? Bool == false, credit["unlimited"] as? Bool == false,
              let primary = rate["primary"] as? [String:Any],
              let used = primary["usedPercent"] as? Int, (0..<95).contains(used)
        else { return false }
        if let other = rate["secondary"], !(other is NSNull) {
            guard let pct = (other as? [String:Any])?["usedPercent"] as? Int, (0..<95).contains(pct) else { return false }
        }
        return true
    }
    static func executable() throws -> URL {
        let path = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        let url = URL(fileURLWithPath:path)
        let rule = #"anchor apple generic and certificate leaf[subject.OU] = "2DC432GLL2" and identifier "codex""#
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue:0)
        guard FileManager.default.isExecutableFile(atPath:path),
              SecStaticCodeCreateWithPath(url as CFURL,flags,&code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString,flags,&requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code,flags,requirement) == errSecSuccess
        else { throw ReaderError.missing }
        return url
    }
}

struct EventStream {
    private(set) var result: Data?
    private(set) var finished = false
    mutating func ingest(_ event: [String:Any]) throws {
        guard let type = event["type"] as? String else { throw ReaderError.output }
        switch type {
        case "thread.started","turn.started": return
        case "turn.completed": finished = true
        case "error","turn.failed":
            let msg = (event["message"] as? String ?? "").lowercased()
            if msg.contains("limit") || msg.contains("quota") { throw ReaderError.quota }
            if msg.contains("login") || msg.contains("auth") { throw ReaderError.account }
            throw ReaderError.connection
        case "item.started","item.updated","item.completed":
            guard let item = event["item"] as? [String:Any], let kind = item["type"] as? String,
                  ["agent_message","reasoning"].contains(kind) else { throw ReaderError.unsafe }
            if kind == "agent_message" && type == "item.completed" {
                guard let text = item["text"] as? String else { throw ReaderError.output }
                result = Data(text.utf8)
            }
        default: throw ReaderError.unsafe
        }
    }
}

protocol TranslationJob: AnyObject, Sendable {
    func cancel()
    func translate(_ batch: Batch, authorize: @escaping () -> Bool) throws -> Checked
}

// One job per batch. No shell, inherited API credentials, temporary book files or stderr logs.
final class CodexJob: TranslationJob, @unchecked Sendable {
    private let lock = NSLock()
    private var child: Process?
    private var failure: ReaderError?
    private let resources: URL
    private let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    init(resources: URL = Bundle.main.resourceURL ?? Bundle.main.bundleURL) { self.resources = resources }

    private func stop(_ process: Process) {
        if process.isRunning {
            process.terminate()
            DispatchQueue.global().asyncAfter(deadline:.now()+1.5) {
                if process.isRunning { kill(process.processIdentifier,SIGKILL) }
            }
        }
    }
    func cancel() {
        lock.lock()
        failure = .cancelled
        let running = child
        lock.unlock()
        if let running { stop(running) }
    }
    private func check() throws {
        lock.lock()
        defer { lock.unlock() }
        if let failure { throw failure }
    }
    private func launch(_ process: Process) throws {
        lock.lock()
        defer { lock.unlock() }
        if let failure { throw failure }
        try process.run()
        child = process
    }

    private func run(_ exe: URL, args: [String], quota: Bool, input: Data, seconds: Double,
                     onLine: ([String:Any],FileHandle) throws -> Bool) throws {
        let task = Process()
        task.executableURL = exe
        task.arguments = args
        task.currentDirectoryURL = work
        task.environment = ["HOME":FileManager.default.homeDirectoryForCurrentUser.path,
                            "PATH":"/usr/bin:/bin:/usr/sbin:/sbin","LANG":"en_US.UTF-8",
                            "RUST_LOG":"off","TMPDIR":work.path]
        let readPipe = Pipe(), writePipe = Pipe()
        task.standardOutput = readPipe
        task.standardInput = writePipe
        task.standardError = FileHandle.nullDevice
        let out = readPipe.fileHandleForReading
        let writer = writePipe.fileHandleForWriting
        try launch(task)
        let timeout = DispatchWorkItem { [weak self,weak task] in
            guard let self, let task else { return }
            self.lock.lock()
            if self.child === task && task.isRunning {
                self.failure = .timeout
                self.stop(task)
            }
            self.lock.unlock()
        }
        DispatchQueue.global().asyncAfter(deadline:.now()+seconds,execute:timeout)
        defer {
            timeout.cancel()
            try? writer.close()
            try? out.close()
            stop(task)
            task.waitUntilExit()
            lock.lock()
            child = nil
            lock.unlock()
        }
        try check()
        try writer.write(contentsOf: input)
        if !quota { try writer.close() }
        var buffer = Data()
        var byteCount = 0
        while true {
            let data = out.availableData
            try check()
            if data.isEmpty { break }
            byteCount += data.count
            guard byteCount < 2_000_000 else { throw ReaderError.output }
            buffer.append(data)
            while let end = buffer.firstIndex(of:10) {
                let row = Data(buffer[..<end])
                buffer.removeSubrange(...end)
                if row.isEmpty { continue }
                guard let dict = try JSONSerialization.jsonObject(with:row) as? [String:Any] else { throw ReaderError.output }
                if try onLine(dict,writer) { return }
            }
        }
        task.waitUntilExit()
        try check()
        if quota { throw ReaderError.account }
        guard task.terminationStatus == 0, buffer.isEmpty else { throw ReaderError.connection }
    }

    private func checkPlan(_ exe: URL) throws {
        let intro = #"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"album_reader","title":"Album Reader","version":"0.1.0"}}}"#
        let request = #"{"method":"initialized"}"# + "\n" + #"{"method":"account/rateLimits/read","id":2,"params":{}}"#
        let args = ["app-server","--stdio","--forced-login-method","chatgpt"] + Guardrails.common
        try run(exe,args:args,quota:true,input:Data((intro+"\n").utf8),seconds:15) { row, writer in
            if row["error"] != nil { throw ReaderError.account }
            switch row["id"] as? Int {
            case 1:
                try writer.write(contentsOf:Data((request+"\n").utf8))
            case 2:
                guard let info = row["result"] as? [String:Any], Guardrails.allow(info) else { throw ReaderError.quota }
                return true
            default: break
            }
            return false
        }
    }

    func translate(_ batch: Batch, authorize: @escaping () -> Bool = { true }) throws -> Checked {
        try check()
        let exe = try Guardrails.executable()
        try FileManager.default.createDirectory(at:work,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:work) }
        let schema = resources.appendingPathComponent("Translation.json")
        let instructions = resources.appendingPathComponent("Instructions.txt")
        guard FileManager.default.isReadableFile(atPath:schema.path),FileManager.default.isReadableFile(atPath:instructions.path)
        else { throw ReaderError.missing }
        try checkPlan(exe)
        try check()
        let instructionPath = String(decoding:try JSONEncoder().encode(instructions.path),as:UTF8.self)
            .replacingOccurrences(of:"\\/",with:"/")
        let flags = ["exec","--ignore-user-config","--ephemeral","--skip-git-repo-check","--no-read-memories",
                     "--no-subagents","--web-search","disabled","--sandbox","read-only","--json","--effort","low"]
        let args = flags + Guardrails.common + Guardrails.http.flatMap { ["-c",$0] } + ["-c","model_instructions_file="+instructionPath,"--output-schema",schema.path,"-"]
        var stream = EventStream()
        guard authorize() else { throw ReaderError.moved }
        try run(exe,args:args,quota:false,input:batch.encoded(),seconds:60) { event, _ in
            try stream.ingest(event)
            return false
        }
        guard stream.finished, let data = stream.result else { throw ReaderError.output }
        try check()
        return try Checked.validate(data,batch:batch)
    }
}
