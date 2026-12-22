import Foundation
import Testing
@testable import CanifKit

/// Un dossier de fichiers d'essai, effacé à la fin.
private final class Scratch {
    let folder: URL

    init() throws {
        let made = FileManager.default.temporaryDirectory
            .appendingPathComponent("canif-shelf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        // /var mène à /private/var: les signets rendent le vrai chemin.
        folder = made.resolvingSymlinksInPath()
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func file(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(name.utf8).write(to: url)
        return url.standardizedFileURL
    }
}

@MainActor
struct FileShelfTests {
    @Test func addKeepsOrderAndSkipsDuplicates() throws {
        let scratch = try Scratch()
        let a = try scratch.file("a.txt"), b = try scratch.file("b.txt")
        withScratchDefaults { defaults in
            let shelf = FileShelf(defaults: defaults)
            #expect(shelf.add([a, b, a]) == 2)
            #expect(shelf.add([b]) == 0)
            #expect(shelf.items.map(\.url) == [a, b])
        }
    }

    @Test func addSkipsMissingFilesAndAcceptsFolders() throws {
        let scratch = try Scratch()
        let missing = scratch.folder.appendingPathComponent("absent.txt")
        withScratchDefaults { defaults in
            let shelf = FileShelf(defaults: defaults)
            #expect(shelf.add([missing, scratch.folder]) == 1)
            #expect(shelf.items.first?.url.path == scratch.folder.standardizedFileURL.path)
        }
    }

    @Test func keptAfterRelaunch() throws {
        let scratch = try Scratch()
        let a = try scratch.file("a.txt"), b = try scratch.file("b.txt")
        withScratchDefaults { defaults in
            FileShelf(defaults: defaults).add([a, b])
            #expect(FileShelf(defaults: defaults).items.map(\.url) == [a, b])
        }
    }

    @Test func removeOneAndAll() throws {
        let scratch = try Scratch()
        let a = try scratch.file("a.txt"), b = try scratch.file("b.txt")
        withScratchDefaults { defaults in
            let shelf = FileShelf(defaults: defaults)
            shelf.add([a, b])
            shelf.remove([shelf.items[0].id])
            #expect(shelf.items.map(\.url) == [b])
            #expect(FileShelf(defaults: defaults).items.map(\.url) == [b])
            shelf.removeAll()
            #expect(shelf.items.isEmpty)
            #expect(FileShelf(defaults: defaults).items.isEmpty)
        }
    }

    @Test func followsMovedFile() throws {
        let scratch = try Scratch()
        let a = try scratch.file("a.txt")
        let moved = scratch.folder.appendingPathComponent("déplacé.txt").standardizedFileURL
        try withScratchDefaults { defaults in
            let shelf = FileShelf(defaults: defaults)
            shelf.add([a])
            try FileManager.default.moveItem(at: a, to: moved)
            shelf.refresh()
            #expect(shelf.items.map(\.url.path) == [moved.path])
            #expect(FileShelf(defaults: defaults).items.map(\.url.path) == [moved.path])
        }
    }

    @Test func deletedFileLeaves() throws {
        let scratch = try Scratch()
        let a = try scratch.file("a.txt"), b = try scratch.file("b.txt")
        try withScratchDefaults { defaults in
            let shelf = FileShelf(defaults: defaults)
            shelf.add([a, b])
            try FileManager.default.removeItem(at: a)
            shelf.refresh()
            #expect(shelf.items.map(\.url) == [b])
            #expect(FileShelf(defaults: defaults).items.map(\.url) == [b])
        }
    }

    @Test func trashCountsAsDeleted() {
        #expect(FileShelf.isInTrash(URL(fileURLWithPath: "/Users/x/.Trash/a.txt")))
        #expect(FileShelf.isInTrash(URL(fileURLWithPath: "/Volumes/Disque/.Trashes/501/a.txt")))
        #expect(!FileShelf.isInTrash(URL(fileURLWithPath: "/Users/x/Documents/a.txt")))
    }
}

struct ShelfSelectionTests {
    private let ids = (0..<5).map { _ in UUID() }

    @Test func plainClickSelectsOne() {
        var selection = ShelfSelection()
        selection.click(ids[1], command: false, shift: false, order: ids)
        selection.click(ids[3], command: false, shift: false, order: ids)
        #expect(selection.selected == [ids[3]])
    }

    @Test func commandClickToggles() {
        var selection = ShelfSelection()
        selection.click(ids[0], command: false, shift: false, order: ids)
        selection.click(ids[2], command: true, shift: false, order: ids)
        #expect(selection.selected == [ids[0], ids[2]])
        selection.click(ids[0], command: true, shift: false, order: ids)
        #expect(selection.selected == [ids[2]])
    }

    @Test func shiftClickSelectsRange() {
        var selection = ShelfSelection()
        selection.click(ids[3], command: false, shift: false, order: ids)
        selection.click(ids[1], command: false, shift: true, order: ids)
        #expect(selection.selected == Set(ids[1...3]))
    }

    @Test func dragTakesSelectionOrJustTheFile() {
        var selection = ShelfSelection()
        selection.click(ids[3], command: false, shift: false, order: ids)
        selection.click(ids[0], command: true, shift: false, order: ids)
        // Dans l'ordre de la Tablette, quel que soit l'ordre des clics.
        #expect(selection.dragged(from: ids[3], order: ids) == [ids[0], ids[3]])
        #expect(selection.dragged(from: ids[2], order: ids) == [ids[2]])
        #expect(ShelfSelection().dragged(from: ids[4], order: ids) == [ids[4]])
    }

    @Test func pruneForgetsRemovedFiles() {
        var selection = ShelfSelection()
        selection.click(ids[0], command: false, shift: false, order: ids)
        selection.click(ids[1], command: true, shift: false, order: ids)
        selection.prune(to: Array(ids[1...]))
        #expect(selection.selected == [ids[1]])
    }
}
