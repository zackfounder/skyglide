import Foundation

/// "Build me a small house here" as a checked list of Minecraft commands. All worked out here, with no model: the same words always give the same house.
/// Places count from the player, who is first turned to look straight south, so the front of everything is three blocks ahead.
/// Whatever is already there stays: blocks go only where there is air, and the ground is only changed where nature made it.
public struct Blueprint: Sendable, Equatable {
    public enum Kind: String, Sendable { case house, tower, wall, bridge, pyramid, pen, platform }
    public let kind: Kind, wide: Int, deep: Int, high: Int, material: String
    public private(set) var commands: [String] = []

    struct Wood { let wall: String, post: String, roof: String, door: String }
    private static let woods = ["oak", "spruce", "birch", "jungle", "acacia", "dark_oak", "cherry"]
    private static let stones = ["stone_brick": ("stone_bricks", "stone_brick_stairs"), "cobblestone": ("cobblestone", "cobblestone_stairs"), "brick": ("bricks", "brick_stairs"), "sandstone": ("sandstone", "sandstone_stairs"), "quartz": ("quartz_block", "quartz_stairs")]
    private static func said(_ t: Set<String>, _ text: String) -> String {
        for (w, m) in [("dark oak", "dark_oak"), ("chene noir", "dark_oak"), ("stone brick", "stone_brick"), ("pierre taillee", "stone_brick")] where text.contains(w) { return m }
        for (w, m) in [("oak", "oak"), ("chene", "oak"), ("spruce", "spruce"), ("sapin", "spruce"), ("birch", "birch"), ("bouleau", "birch"), ("jungle", "jungle"), ("acacia", "acacia"), ("cherry", "cherry"), ("cerisier", "cherry"), ("cobblestone", "cobblestone"), ("stone", "stone_brick"), ("pierre", "stone_brick"), ("castle", "stone_brick"), ("chateau", "stone_brick"), ("brick", "brick"), ("bricks", "brick"), ("brique", "brick"), ("briques", "brick"), ("sandstone", "sandstone"), ("gres", "sandstone"), ("quartz", "quartz")] where t.contains(w) { return m }
        return ""
    }
    private var wood: Wood {
        if let s = Self.stones[material] { return Wood(wall: s.0, post: s.0 == "bricks" ? "stone_bricks" : s.0, roof: s.1, door: "oak") }
        return Wood(wall: "\(material)_planks", post: "\(material)_log", roof: "\(material)_stairs", door: material)
    }

    /// Nil when the words name nothing that can be built here.
    public init?(_ words: String) {
        let text = words.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased(), list = text.split { !$0.isLetter && !$0.isNumber }.map(String.init), t = Set(list)
        func has(_ w: String...) -> Bool { w.contains(where: t.contains) }
        let k: Kind
        if has("house", "cabin", "hut", "home", "cottage", "maison", "cabane", "chalet") { k = .house } else if has("tower", "tour", "lighthouse", "phare") { k = .tower } else if has("pyramid", "pyramide") { k = .pyramid }
        else if has("bridge", "pont") { k = .bridge } else if has("pen", "fence", "paddock", "enclos", "cloture", "barriere") { k = .pen } else if has("wall", "mur", "muraille") { k = .wall } else if has("platform", "floor", "plateforme", "sol", "dalle") { k = .platform } else { return nil }
        let small = has("small", "little", "tiny", "mini", "petit", "petite"), big = has("big", "large", "huge", "giant", "grand", "grande", "enorme", "geant", "geante")
        func pick(_ s: Int, _ m: Int, _ l: Int) -> Int { small ? s : big ? l : m }
        // "20 long", "de 20 blocs de long", "12 high", "haut de 12". A number that names something else is left alone.
        func number(_ after: Set<String>, _ limits: ClosedRange<Int>) -> Int? {
            for (i, w) in list.enumerated() { guard let n = Int(w) else { continue }; let near = list[max(0, i - 2)..<min(list.count, i + 4)]; if near.contains(where: after.contains) { return min(max(n, limits.lowerBound), limits.upperBound) } }
            return nil
        }
        let long = number(["long", "length", "longueur"], 3...40), tall = number(["high", "tall", "height", "haut", "haute", "hauteur"], 3...24)
        kind = k; let m = Self.said(t, text)
        switch k {
        case .house: (wide, deep, high) = (pick(7, 9, 13), pick(7, 9, 11), pick(4, 4, 5)); material = m.isEmpty ? "oak" : m
        case .tower: (wide, deep, high) = (pick(5, 5, 7), pick(5, 5, 7), tall ?? pick(8, 12, 20)); material = m.isEmpty ? "stone_brick" : m
        case .wall: (wide, deep, high) = (long.map { $0 | 1 } ?? pick(9, 15, 31), 1, tall ?? pick(3, 4, 6)); material = m.isEmpty ? "cobblestone" : m
        case .bridge: (wide, deep, high) = (5, long ?? pick(9, 15, 30), 1); material = m.isEmpty ? "oak" : m
        case .pyramid: let n = pick(9, 13, 21); (wide, deep, high) = (n, n, n / 2 + 1); material = m.isEmpty ? "sandstone" : m
        case .pen: let n = pick(7, 9, 15); (wide, deep, high) = (n, n, 1); material = Self.woods.contains(m) ? m : "oak"
        case .platform: let n = pick(5, 9, 15); (wide, deep, high) = (n, n, 1); material = m.isEmpty ? "oak" : m
        }
        plan()
    }
    private static func at(_ n: Int) -> String { "~\(n)" }
    private mutating func fill(_ x: ClosedRange<Int>, _ y: ClosedRange<Int>, _ z: ClosedRange<Int>, _ block: String, _ how: String = "keep") {
        commands.append("/fill \(Self.at(x.lowerBound)) \(Self.at(y.lowerBound)) \(Self.at(z.lowerBound)) \(Self.at(x.upperBound)) \(Self.at(y.upperBound)) \(Self.at(z.upperBound)) \(block) \(how)")
    }
    private mutating func set(_ x: Int, _ y: Int, _ z: Int, _ block: String) { commands.append("/setblock \(Self.at(x)) \(Self.at(y)) \(Self.at(z)) \(block) keep") }
    /// Tall grass, flowers, snow and water go. Nothing else does.
    private mutating func clear(_ x: ClosedRange<Int>, _ y: ClosedRange<Int>, _ z: ClosedRange<Int>) { fill(x, y, z, "air", "replace #minecraft:replaceable") }
    /// A floor in the ground: only grass, earth, sand and holes are replaced.
    private mutating func floor(_ x: ClosedRange<Int>, _ z: ClosedRange<Int>, _ block: String) { for n in ["grass_block", "#minecraft:dirt", "sand", "#minecraft:replaceable"] { fill(x, -1...(-1), z, block, "replace \(n)") } }
    private mutating func walls(_ x: ClosedRange<Int>, _ y: ClosedRange<Int>, _ z: ClosedRange<Int>, _ block: String) {
        for f in [z.lowerBound, z.upperBound] { fill(x, y, f...f, block) }
        for s in [x.lowerBound, x.upperBound] { fill(s...s, y, z, block) }
    }
    private mutating func door(_ z: Int) { set(0, 0, z, "\(wood.door)_door[facing=south,half=lower]"); set(0, 1, z, "\(wood.door)_door[facing=south,half=upper]") }

    private mutating func plan() {
        let r = wide / 2, z0 = 3, z1 = 3 + deep - 1, w = wood, x = -r...r, z = z0...z1
        commands = ["/tp @s ~ ~ ~ 0 10"]
        switch kind {
        case .house:
            clear(-r - 1...r + 1, 0...high + r, z0 - 1...z1 + 1); floor(x, z, w.wall)
            // Doors and windows first. The walls then go round them, since they only fill air.
            door(z0)
            let mid = (z0 + z1) / 2
            for s in [-r, r] { fill(s...s, 1...2, mid - 1...mid + 1, "glass") }
            for s in [-1, 1] { let c = s * (r + 1) / 2; fill(c...c, 1...2, z0...z0, "glass") }
            fill(-1...1, 1...2, z1...z1, "glass")
            for a in [-r, r] { for b in [z0, z1] { fill(a...a, 0...high - 1, b...b, w.post) } }
            walls(x, 0...high - 1, z, w.wall)
            for i in 0...r {
                let y = high + i, e = r + 1 - i
                fill(-e...(-e), y...y, z0 - 1...z1 + 1, "\(w.roof)[facing=east]"); fill(e...e, y...y, z0 - 1...z1 + 1, "\(w.roof)[facing=west]")
                if i == r { fill(0...0, y...y, z0 - 1...z1 + 1, w.wall) } else { for g in [z0, z1] { fill(-(r - i)...(r - i), y...y, g...g, w.wall) } }
            }
            for a in [-r + 1, r - 1] { set(a, 0, z0 + 1, "lantern"); set(a, 0, z1 - 1, a < 0 ? "crafting_table" : "chest[facing=north]") }
        case .tower:
            clear(x, 0...high + 1, z); floor(x, z, w.wall); door(z0)
            for y in stride(from: 3, to: high - 1, by: 4) { for s in [-r, r] { set(s, y, (z0 + z1) / 2, "glass") } }
            walls(x, 0...high - 1, z, w.wall)
            set(0, high, z1, w.wall)
            fill(0...0, 0...high, z1 - 1...z1 - 1, "ladder[facing=north]")       // it needs the wall behind it, so it comes after
            fill(x, high...high, z, w.wall)
            for a in stride(from: -r, through: r, by: 2) { for b in [z0, z1] { set(a, high + 1, b, w.wall) } }
            set(-r + 1, 0, z0 + 1, "lantern")
        case .wall: clear(x, 0...high, z0...z0); fill(x, 0...high - 1, z0...z0, w.wall); for a in stride(from: -r, through: r, by: 2) { set(a, high, z0, w.wall) }
        case .bridge:
            fill(-2...2, -1...(-1), 2...deep + 1, w.wall); for s in [-2, 2] { fill(s...s, 0...0, 2...deep + 1, Self.woods.contains(material) ? "\(material)_fence" : "cobblestone_wall") }
        case .pyramid: clear(x, 0...high, z); for i in 0..<high { fill(-(r - i)...(r - i), i...i, z0 + i...z1 - i, w.wall) }
        case .pen: clear(x, 0...0, z); set(0, 0, z0, "\(material)_fence_gate[facing=south]"); walls(x, 0...0, z, "\(material)_fence")
        case .platform: floor(x, z, w.wall)
        }
    }
    public func name(_ french: Bool) -> String {
        let n: [Kind: (String, String)] = [.house: ("house", "maison"), .tower: ("tower", "tour"), .wall: ("wall", "mur"), .bridge: ("bridge", "pont"), .pyramid: ("pyramid", "pyramide"), .pen: ("pen", "enclos"), .platform: ("platform", "plateforme")]; return french ? n[kind]!.1 : n[kind]!.0
    }
    /// Everything such a sentence may hold. One other word, such as "bigger", "hole" or "walk", and it may mean something else.
    private static let plain: Set<String> = ["build", "make", "construct", "construis", "construire", "fais", "batis", "me", "moi", "can", "could", "you", "please", "peux", "pourrais", "tu", "pouvez", "vous", "s", "il", "te", "plait", "a", "an", "un", "une", "of", "out", "in", "with", "en", "de", "d", "avec",
        "here", "ici", "la", "now", "maintenant", "right", "front", "devant", "world", "monde", "minecraft", "small", "little", "tiny", "mini", "big", "large", "huge", "giant", "petit", "petite", "grand", "grande", "enorme", "geant", "geante", "long", "length", "longueur", "high", "tall", "height", "haut", "haute", "hauteur", "block", "blocks", "bloc", "blocs",
        "house", "cabin", "hut", "home", "cottage", "maison", "cabane", "chalet", "tower", "tour", "lighthouse", "phare", "pyramid", "pyramide", "bridge", "pont", "pen", "fence", "paddock", "enclos", "cloture", "barriere", "wall", "mur", "muraille", "platform", "floor", "plateforme", "sol", "dalle",
        "wood", "wooden", "bois", "oak", "dark", "chene", "noir", "spruce", "sapin", "birch", "bouleau", "jungle", "acacia", "cherry", "cerisier", "cobblestone", "stone", "pierre", "taillee", "castle", "chateau", "brick", "bricks", "brique", "briques", "sandstone", "gres", "quartz"]
    /// "Build me a small house here" and nothing more. Anything else is for the model.
    public static func asked(_ text: String) -> Blueprint? {
        let t = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard t.count <= 14, !Set(t).isDisjoint(with: ["build", "make", "construct", "construis", "construire", "fais", "batis"]), t.allSatisfy({ plain.contains($0) || Int($0) != nil }),
              !t.contains("tour") || t.contains("une") else { return nil }      // "fais un tour" is a walk, "une tour" is a tower
        return Blueprint(text)
    }
}
