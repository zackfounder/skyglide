import CryptoKit
import XCTest
import GlideKit
@testable import GlideSafety

/// A key in memory in place of the chip. It wants a pass that still holds, like the real one.
final class SoftEnclave: Enclave, @unchecked Sendable {
    var isAvailable = true
    /// Every blob that was handed over. A real chip can take the Mac down when one of them is not its own, so most tests want none.
    var given: [Data] = []
    func make() throws -> (blob: Data, publicKey: Data) { let k = P256.KeyAgreement.PrivateKey(); return (k.rawRepresentation, k.publicKey.x963Representation) }
    func agree(_ blob: Data, with peer: Data, pass: PresencePass) throws -> SharedSecret {
        given.append(blob)
        guard (pass as? FakePass)?.holds != false else { throw VaultError.locked }
        guard let k = try? P256.KeyAgreement.PrivateKey(rawRepresentation: blob), let p = try? P256.KeyAgreement.PublicKey(x963Representation: peer) else { throw VaultError.damaged }
        return try k.sharedSecretFromKeyAgreement(with: p)
    }
}
final class FakePass: PresencePass, @unchecked Sendable { var holds = true; func end() { holds = false } }
final class FakePresence: Presence, @unchecked Sendable {
    let lock = NSLock(); var reasons: [String] = [], passes: [FakePass] = [], says = true, during: (@Sendable () -> Void)?
    func ask(_ reason: String) async -> PresencePass? { lock.withLock { reasons.append(reason) }; during?(); guard says else { return nil }; let p = FakePass(); lock.withLock { passes.append(p) }; return p }
}
final class MemoryDisk: VaultDisk, @unchecked Sendable {
    var data: Data?, fails = false
    func read() throws -> Data? { data }
    func write(_ d: Data) throws { if fails { throw VaultError.disk }; data = d }
    func remove() throws { data = nil }
}
final class MemoryMarks: VaultMarks, @unchecked Sendable { var mark: Data? }

final class VaultTests: XCTestCase {
    let disk = MemoryDisk(), marks = MemoryMarks(), chip = SoftEnclave(), pass = FakePass(), one = "Zq7Rk2Xw9Lm4Tb8Vn3Hc", two = "another-Value-55"
    let site = SecretPlace.host("vercel.com"), other = SecretPlace.host("example.com")
    lazy var vault = Vault(enclave: chip, disk: disk, marks: marks)
    @discardableResult func fill() throws -> (SecretItem, SecretItem) { (try vault.add("Vercel password", kind: .password, places: [site], value: SecretBytes(one), pass), try vault.add("Mail key", kind: .key, places: [other], value: SecretBytes(two), pass)) }
    func fails(_ e: VaultError, _ f: () throws -> Void, _ m: String = "", line: UInt = #line) { XCTAssertThrowsError(try f(), m, line: line) { XCTAssertEqual($0 as? VaultError, e, m, line: line) } }
    /// Changed by somebody who knows the format and works its sum out again.
    func forge(_ change: (inout Vault.File) throws -> Void) rethrows { var f = try! JSONDecoder().decode(Vault.File.self, from: disk.data!); try change(&f); f.sum = Vault.sum(f); disk.data = try! Vault.sorted(f) }
    /// Refused by every way in, and the chip never heard of it.
    func never(_ e: VaultError?, _ m: String = "", accepted: Bool = true, line: UInt = #line) {
        let n = chip.given.count, id = UUID(), disk = self.disk.data, mark = marks.mark
        var all: [() throws -> Void] = [{ _ = try self.vault.items(self.pass) }, { _ = try self.vault.value(id, for: self.site, self.pass) }, { _ = try self.vault.reveal(id, self.pass) }, { try self.vault.each(self.pass) { _ in } }, { try self.vault.allow(self.site, for: id, self.pass) },
            { try self.vault.remove(id, self.pass) }, { try self.vault.add("New", kind: .key, places: [], value: SecretBytes("a-new-value-1"), self.pass) }, { try self.vault.check() }]
        if accepted { all += [{ try self.vault.acceptOlder(self.pass) }, { try self.vault.check(acceptOlder: true) }] }
        for f in all { XCTAssertThrowsError(try f(), m, line: line) { if let e { XCTAssertEqual($0 as? VaultError, e, m, line: line) } } }
        XCTAssertEqual(chip.given.count, n, "the chip was asked: \(m)", line: line); XCTAssertEqual(self.disk.data, disk, m, line: line); XCTAssertEqual(marks.mark, mark, m, line: line)
    }
    func file(_ change: (inout [String: Any]) -> Void) { var o = try! JSONSerialization.jsonObject(with: disk.data!) as! [String: Any]; change(&o); disk.data = try! JSONSerialization.data(withJSONObject: o, options: .sortedKeys) }

    func testInAndOutOnlyForItsPlace() throws {
        XCTAssertFalse(vault.exists); let (a, b) = try fill(); XCTAssertTrue(vault.exists)
        XCTAssertEqual(try vault.items(pass).map(\.name), ["Vercel password", "Mail key"])
        XCTAssertEqual(try vault.value(a.id, for: site, pass).text(), one); XCTAssertEqual(try vault.value(b.id, for: other, pass).text(), two)
        fails(.wrongPlace) { _ = try vault.value(a.id, for: other, pass) }
        fails(.wrongPlace) { _ = try vault.value(a.id, for: .host("www.vercel.com"), pass) }
        try vault.allow(other, for: a.id, pass); XCTAssertEqual(try vault.value(a.id, for: other, pass).text(), one); XCTAssertEqual(try vault.value(a.id, for: site, pass).text(), one)
        fails(.nameTaken) { try vault.add("vercel  PASSWORD", kind: .key, places: [], value: SecretBytes(two), pass) }
        try vault.remove(a.id, pass); fails(.notFound) { _ = try vault.reveal(a.id, pass) }; XCTAssertEqual(try vault.reveal(b.id, pass).text(), two)
        try vault.removeAll(); XCTAssertFalse(vault.exists); XCTAssertNil(marks.mark)
    }
    func testNothingReadableOnDisk() throws {
        try fill(); let t = String(decoding: disk.data! + marks.mark!, as: UTF8.self)
        for w in [one, two, "Vercel", "vercel", "Mail", "example.com", "password"] { XCTAssertFalse(t.contains(w)); XCTAssertFalse(t.contains(Data(w.utf8).base64EncodedString().prefix(8))) }
    }
    func testNeedsPresenceEveryTime() throws {
        let (a, _) = try fill(); pass.end()
        fails(.locked) { _ = try vault.items(pass) }; fails(.locked) { _ = try vault.value(a.id, for: site, pass) }; fails(.locked) { _ = try vault.reveal(a.id, pass) }; fails(.locked) { try vault.allow(other, for: a.id, pass) }
    }
    func testNoChipNoVault() { chip.isAvailable = false; fails(.noEnclave) { try fill() }; XCTAssertNil(disk.data) }
    func testAnotherMacCannotOpenIt() throws { try fill(); let k = P256.KeyAgreement.PrivateKey().rawRepresentation.base64EncodedString(); file { $0["key"] = k }; fails(.damaged) { _ = try vault.items(pass) } }

    func testEveryChangedByteIsNoticed() throws {
        try fill(); let good = disk.data!; var open = 0, tried = 0
        for i in stride(from: 0, to: good.count, by: 3) {
            var d = good; d[i] ^= 1; disk.data = d; tried += 1
            if (try? vault.items(pass)) != nil { open += 1 }
        }
        XCTAssertEqual(open, 0); print("vault: \(tried) changed bytes, \(open) went unnoticed")
        disk.data = good; XCTAssertEqual(try vault.items(pass).count, 2)
    }
    /// The mark catches any change. This shows that the seals do so too, each by itself.
    func testSealsHoldWithoutTheMark() throws {
        let (a, b) = try fill(), good = disk.data!
        func age(_ f: () throws -> Void) { fails(.damaged, f) }
        forge { let x = $0.values[a.id.uuidString]; $0.values[a.id.uuidString] = $0.values[b.id.uuidString]; $0.values[b.id.uuidString] = x }
        age { try vault.acceptOlder(pass) }
        disk.data = good; forge { $0.values[a.id.uuidString] = nil }; age { try vault.acceptOlder(pass) }
        // An old value of the same entry, from before a place was added.
        disk.data = good; let old = try JSONDecoder().decode(Vault.File.self, from: good).values[a.id.uuidString]!
        try vault.allow(other, for: a.id, pass); forge { $0.values[a.id.uuidString] = old }; age { try vault.acceptOlder(pass) }
        disk.data = good; forge { $0.index[20] ^= 1 }; age { try vault.acceptOlder(pass) }
        disk.data = good; forge { $0.peer = P256.KeyAgreement.PrivateKey().publicKey.x963Representation }; age { try vault.acceptOlder(pass) }
        for g in chip.given { XCTAssertEqual(g, chip.given[0], "always its own blob") }
        disk.data = good; file { $0["id"] = UUID().uuidString }; age { try vault.acceptOlder(pass) }
        disk.data = good; forge { $0.format = 3 }; age { try vault.acceptOlder(pass) }
    }
    func testAnOldFilePutBack() throws {
        let (a, _) = try fill(), old = disk.data!; try vault.remove(a.id, pass)
        disk.data = old; fails(.older) { _ = try vault.items(pass) }; fails(.older) { _ = try vault.value(a.id, for: site, pass) }
        try vault.acceptOlder(pass); XCTAssertEqual(try vault.items(pass).count, 2, "the user chose to go on with it")
        // Written down as a limit: file and mark both put back are not noticed.
        let f = disk.data, m = marks.mark; try vault.remove(a.id, pass); disk.data = f; marks.mark = m; XCTAssertEqual(try vault.items(pass).count, 2)
    }
    // MARK: Nothing but its own blob ever reaches the chip
    func testNoChangedBlobReachesTheChip() throws {
        try fill(); let good = disk.data!, mark = marks.mark!, key = try JSONDecoder().decode(Vault.File.self, from: good).key; var tried = 0
        func bad(_ k: Data, _ m: String) {
            for honest in [true, false] {      // damage alone, and by somebody who works out the sum again
                disk.data = good; if honest { file { $0["key"] = k.base64EncodedString() } } else { forge { $0.key = k } }
                never(honest ? .damaged : nil, m); tried += 1
            }
        }
        for i in key.indices { for bit in [UInt8(1), 0x80, 0xFF] { var k = key; k[i] ^= bit; bad(k, "byte \(i)") } }
        for n in 0..<key.count { bad(Data(key.prefix(n)), "cut to \(n)") }
        for more in [Data([0]), Data(count: 100), key] { bad(key + more, "longer"); bad(more + key, "longer in front") }
        bad(Data(count: key.count), "zeros")
        // Another vault's blob, from this very Mac.
        let d = MemoryDisk(), m = MemoryMarks(), v = Vault(enclave: chip, disk: d, marks: m); try v.add("Other", kind: .key, places: [], value: SecretBytes(two), pass)
        bad(try JSONDecoder().decode(Vault.File.self, from: d.data!).key, "swapped with another vault's")
        disk.data = d.data; never(.unknown, "the whole file of another vault"); disk.data = good; marks.mark = m.mark; never(.unknown, "the settings of another vault")
        marks.mark = mark; XCTAssertEqual(try vault.items(pass).count, 2); print("vault: \(tried) wrong blobs, none reached the chip")
    }
    func testNoChangedFileReachesTheChip() throws {
        try fill(); let good = disk.data!, n = chip.given.count
        for i in good.indices { var d = good; d[i] ^= 1; disk.data = d; XCTAssertThrowsError(try vault.items(pass)); XCTAssertEqual(chip.given.count, n, "byte \(i)") }
        for c in stride(from: 0, to: good.count, by: 7) { disk.data = Data(good.prefix(c)); XCTAssertThrowsError(try vault.items(pass)); XCTAssertThrowsError(try vault.acceptOlder(pass)) }
        disk.data = Data(); never(.damaged, "empty"); disk.data = good + good; never(.damaged, "twice"); disk.data = Data("{}".utf8); never(.damaged); XCTAssertEqual(chip.given.count, n)
    }
    func testWithoutItsMarkItStaysClosed() throws {
        try fill(); let good = disk.data!, mark = marks.mark!
        marks.mark = nil; never(.unknown, "restored settings"); marks.mark = Data("x".utf8); never(.unknown, "a broken mark")
        func change(_ f: (inout Vault.Mark) -> Void) { var m = try! JSONDecoder().decode(Vault.Mark.self, from: mark); f(&m); marks.mark = try! Vault.sorted(m) }
        change { $0.key[3] ^= 1 }; never(.unknown); change { $0.size += 1 }; never(.unknown); change { $0.vault = UUID() }; never(.unknown); change { $0.mac[0] ^= 1 }; never(.unknown)
        change { $0.sums = [] }; never(.older, "no sum", accepted: false)
        // A mark somebody wrote by hand is found out once the real key is there.
        change { $0.proof[0] ^= 1 }; fails(.older) { _ = try vault.items(pass) }
        marks.mark = mark; XCTAssertEqual(try vault.items(pass).count, 2); XCTAssertEqual(disk.data, good)
        marks.mark = nil; try vault.removeAll(); try fill(); XCTAssertEqual(try vault.items(pass).count, 2, "after deleting it, one can begin again")
    }
    func testAnOlderFileAsksBeforeTheChip() throws {
        let (a, _) = try fill(), old = disk.data!; try vault.remove(a.id, pass); disk.data = old
        never(.older, accepted: false); XCTAssertNoThrow(try vault.check(acceptOlder: true)); try vault.acceptOlder(pass); XCTAssertEqual(try vault.items(pass).count, 2)
        // Its key is still checked when the user goes on with an older copy.
        try vault.remove(a.id, pass); disk.data = old; forge { $0.key[0] ^= 1 }; never(.unknown)
    }
    func testAnotherMacNeverAsksTheChip() throws {
        try fill(); let c = chip, d = disk, m = marks
        for tag in [Data("another Mac".utf8), nil] {
            let v = Vault(enclave: c, disk: d, marks: m, machine: { tag }), n = c.given.count
            for f in [{ _ = try v.items(self.pass) }, { try v.acceptOlder(self.pass) }, { try v.check() }] as [() throws -> Void] { fails(.damaged, f) }; XCTAssertEqual(c.given.count, n)
        }
        XCTAssertNotNil(Machine.tag); XCTAssertEqual(Machine.tag, Machine.tag)
    }
    /// The last line of defence, with a chip that only counts. Never with the real one.
    final class CountingChip: RawChip, @unchecked Sendable {
        let isAvailable = true, soft = SoftEnclave()
        func make() throws -> (blob: Data, publicKey: Data) { try soft.make() }
        func agree(_ blob: Data, with p: P256.KeyAgreement.PublicKey, pass: PresencePass) throws -> SharedSecret { try soft.agree(blob, with: p.x963Representation, pass: pass) }
    }
    func testTheLastLineOfDefence() throws {
        let c = CountingChip(), here = Data("this Mac".utf8), e = ChipEnclave(c, machine: { here }), peer = P256.KeyAgreement.PrivateKey().publicKey.x963Representation, k = try e.make(), n = k.blob.count
        _ = try e.agree(k.blob, with: peer, pass: pass); XCTAssertEqual(c.soft.given.count, 1); let raw = c.soft.given[0]; XCTAssertTrue(k.blob.suffix(raw.count) == raw && n > raw.count)
        func no(_ b: Data, _ m: String, _ p: Data? = nil, _ x: ChipEnclave? = nil) { fails(.damaged, { _ = try (x ?? e).agree(b, with: p ?? peer, pass: pass) }, m) }
        for i in 0..<n { for bit in 0..<8 { var b = k.blob; b[i] ^= 1 << bit; no(b, "byte \(i)") } }
        for i in 0..<n { no(Data(k.blob.prefix(i)), "cut to \(i)") }
        no(k.blob + Data([0]), "longer"); no(k.blob + k.blob, "twice"); no(raw, "without its cover"); no(Data(count: n), "zeros"); no(k.blob, "a bad other half", Data(count: 65))
        no(k.blob, "another Mac", nil, ChipEnclave(c, machine: { Data("another".utf8) })); no(k.blob, "a Mac without a name", nil, ChipEnclave(c, machine: { nil }))
        XCTAssertEqual(c.soft.given.count, 1, "only the whole one arrived"); _ = try e.agree(k.blob, with: peer, pass: pass); XCTAssertEqual(c.soft.given, [raw, raw])
    }

    func testAFailedWriteLosesNothing() throws {
        try fill(); disk.fails = true
        fails(.disk) { try vault.add("Third", kind: .key, places: [], value: SecretBytes("third-value-1"), pass) }
        disk.fails = false; XCTAssertEqual(try vault.items(pass).count, 2); disk.data = nil; XCTAssertTrue(vault.isMissing)
    }

    func testFileOnDisk() throws {
        let dir = temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("Vault/vault.json"), d = FileDisk(url), v = Vault(enclave: chip, disk: d, marks: marks), fm = FileManager.default
        try v.add("Vercel password", kind: .password, places: [site], value: SecretBytes(one), pass)
        func mode(_ p: String) -> Int { (try! fm.attributesOfItem(atPath: p)[.posixPermissions] as! NSNumber).intValue }
        XCTAssertEqual(mode(url.path), 0o600); XCTAssertEqual(mode(url.deletingLastPathComponent().path), 0o700)
        XCTAssertEqual(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), ["vault.json"], "no copy is left beside it")
        chmod(url.path, 0o644); fails(.unsafeFile) { _ = try v.items(pass) }; chmod(url.path, 0o600); XCTAssertEqual(try v.items(pass).count, 1)
        let real = dir.appendingPathComponent("real"); try fm.moveItem(at: url, to: real); try fm.createSymbolicLink(at: url, withDestinationURL: real); fails(.unsafeFile) { _ = try v.items(pass) }
        try v.removeAll(); XCTAssertFalse(v.exists); XCTAssertTrue(fm.fileExists(atPath: real.path), "a link is removed, not what it points to")
        let name = "glide.test.\(UUID().uuidString)", u = UserDefaults(suiteName: name)!; defer { u.removePersistentDomain(forName: name) }
        let m = DefaultsMarks(u, key: "t"); m.mark = Data([1]); XCTAssertEqual(m.mark, Data([1])); m.mark = nil; XCTAssertNil(m.mark)
    }
    /// The real chip, with a key that needs no presence, so no question ever appears. It only ever gets the blob it made a moment ago, unchanged.
    /// Never add a test here that changes, cuts or makes up a blob: that brought down a whole Mac once. `CountingChip` is for those.
    func testTheRealChip() throws {
        let e = ChipEnclave(presence: false); try XCTSkipUnless(e.isAvailable, "this Mac has no enclave")
        let v = Vault(enclave: e, disk: disk, marks: marks), a = try v.add("Vercel password", kind: .password, places: [site], value: SecretBytes(one), pass)
        let t = Date(); for _ in 0..<10 { XCTAssertEqual(try v.value(a.id, for: site, pass).text(), one) }
        print("vault: a value out of the real chip in \(Int(-t.timeIntervalSinceNow * 100)) ms")
        XCTAssertNoThrow(try ChipEnclave.access(presence: true))      // only described, never used
    }
}
