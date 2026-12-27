import GlideKit

/// The text fields of a window by their place in it, to tell which form a password field belongs to. No text of the page is kept.
struct FieldMap {
    /// `path`: which child of which child, from the window down.
    struct Field { let path: [Int], secret: Bool, web: Bool, search: Bool }
    var fields: [Field] = [], web = false, whole = true

    /// `cursor`: the number of the field with the cursor, if it is in one.
    func asks(at cursor: Int?) -> PageAsk {
        // The address bar is no field of the page.
        let mine = fields.indices.filter { !web || fields[$0].web }, secrets = mine.filter { fields[$0].secret }, others = mine.filter { !fields[$0].secret && !fields[$0].search }
        guard !secrets.isEmpty else { return web && !whole ? .unknown : .none }
        if let c = cursor, secrets.contains(c) { return .cursor }
        let forms = secrets.map { s in form(fields[s].path, others.map { fields[$0].path }) }
        if let c = cursor, mine.contains(c) { return forms.contains { fields[c].path.starts(with: $0) } ? .field : .none }
        return whole && others.contains { o in !forms.contains { fields[o].path.starts(with: $0) } } ? .elsewhere : .field
    }
    /// The smallest part of the window that holds this field and another one. A field alone on its page is its own form.
    private func form(_ p: [Int], _ others: [[Int]]) -> [Int] {
        let n = others.map { o in zip(p, o).prefix { $0 == $1 }.count }.max() ?? 0; return Array(p.prefix(n))
    }
}
