import Foundation

/// A simple table in a note. Rows and columns have identities and each cell is stored
/// under its column, so two people can fill in different cells at the same time and
/// both changes stay (see `JSONMerge`).
struct NestTable: Codable, Hashable {
    struct Column: Identifiable, Codable, Hashable {
        var id = UUID()
    }
    struct Row: Identifiable, Codable, Hashable {
        var id = UUID()
        var cells: [String: String] = [:]
    }
    static let maxColumns = 12
    static let maxRows = 200

    var columns: [Column]
    var rows: [Row]

    init(rows: Int = 2, columns: Int = 2) {
        self.columns = (0..<max(1, columns)).map { _ in Column() }
        self.rows = (0..<max(1, rows)).map { _ in Row() }
    }

    init(_ texts: [[String]]) {
        self.init(rows: texts.count, columns: texts.map(\.count).max() ?? 1)
        replace(with: texts)
    }

    subscript(row: UUID, column: UUID) -> String {
        get { rows[id: row]?.cells[column.uuidString] ?? "" }
        set { rows[id: row]?.cells[column.uuidString] = newValue.isEmpty ? nil : newValue }
    }

    /// The cells as text, row by row.
    var texts: [[String]] { rows.map { row in columns.map { row.cells[$0.id.uuidString] ?? "" } } }
    var isBlank: Bool { rows.allSatisfy { isBlank($0) } }
    func isBlank(_ row: Row) -> Bool { columns.allSatisfy { (row.cells[$0.id.uuidString] ?? "").isEmpty } }

    /// New contents. Rows and columns keep their identity by position, so only what differs changes.
    mutating func replace(with texts: [[String]]) {
        let texts = texts.prefix(Self.maxRows).map { Array($0.prefix(Self.maxColumns)) }
        let width = max(1, texts.map(\.count).max() ?? 1)
        let height = max(1, texts.count)
        while columns.count < width { columns.append(Column()) }
        while rows.count < height { rows.append(Row()) }
        columns.removeLast(columns.count - width)
        rows.removeLast(rows.count - height)
        for index in rows.indices {
            let line = index < texts.count ? texts[index] : []
            var cells: [String: String] = [:]
            for (column, text) in zip(columns, line) where !text.isEmpty { cells[column.id.uuidString] = text }
            rows[index].cells = cells
        }
    }

    @discardableResult
    mutating func addRow(at index: Int? = nil) -> UUID? {
        guard rows.count < Self.maxRows else { return nil }
        let row = Row()
        rows.insert(row, at: min(index ?? rows.count, rows.count))
        return row.id
    }

    mutating func addColumn(at index: Int? = nil) {
        guard columns.count < Self.maxColumns else { return }
        columns.insert(Column(), at: min(index ?? columns.count, columns.count))
    }

    mutating func remove(row id: UUID) {
        guard rows.count > 1 else { return }
        rows.removeAll { $0.id == id }
    }

    mutating func remove(column id: UUID) {
        guard columns.count > 1 else { return }
        columns.removeAll { $0.id == id }
        for index in rows.indices { rows[index].cells[id.uuidString] = nil }
    }
}
