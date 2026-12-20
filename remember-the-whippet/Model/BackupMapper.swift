import Foundation
import SwiftData

/// Copies the app's data into backup records, and rebuilds the app's data from them.
@MainActor
enum BackupMapper {
    static func snapshot(_ context: ModelContext) throws -> Backup {
        let tasks = try context.fetch(FetchDescriptor<TaskItem>())
        let tags = try context.fetch(FetchDescriptor<Tag>())
        let lists = try context.fetch(FetchDescriptor<SmartList>())
        return Backup(
            tasks: tasks.map { task in
                BackupTask(
                    id: task.id, name: task.name, dueDate: task.dueDate, hasDueTime: task.hasDueTime,
                    priority: task.priority, completedAt: task.completedAt, postponeCount: task.postponeCount,
                    createdAt: task.createdAt, modifiedAt: task.modifiedAt, checklist: task.checklist,
                    repeatRule: task.repeatRule, previousOccurrenceID: task.previousOccurrenceID, rtmID: task.rtmID,
                    inInbox: task.inInbox, inboxRowID: task.inboxRowID,
                    tags: task.sortedTags.map(\.name),
                    notes: task.sortedNotes.map { BackupNote(id: $0.id, body: $0.body, createdAt: $0.createdAt) })
            },
            tags: tags.map { BackupTag(id: $0.id, name: $0.name, colourName: $0.colourName, emoji: $0.emoji) },
            smartLists: lists.map { BackupSmartList(id: $0.id, name: $0.name, query: $0.query, sortOrder: $0.sortOrder) })
    }

    /// Deletes everything in the app and rebuilds it from the backup, keeping every id.
    static func restore(_ backup: Backup, into context: ModelContext) throws {
        try context.delete(model: TaskItem.self)
        try context.delete(model: Note.self)
        try context.delete(model: Tag.self)
        try context.delete(model: SmartList.self)

        var tagsByName: [String: Tag] = [:]
        for record in backup.tags {
            let tag = Tag(name: record.name, colourName: record.colourName, emoji: record.emoji)
            tag.id = record.id
            context.insert(tag)
            tagsByName[record.name] = tag
        }
        for record in backup.smartLists {
            let list = SmartList(name: record.name, query: record.query, sortOrder: record.sortOrder)
            list.id = record.id
            context.insert(list)
        }
        for record in backup.tasks {
            let task = TaskItem(name: record.name)
            task.id = record.id
            task.dueDate = record.dueDate
            task.hasDueTime = record.hasDueTime
            task.priority = record.priority
            task.completedAt = record.completedAt
            task.postponeCount = record.postponeCount
            task.createdAt = record.createdAt
            task.checklist = record.checklist
            task.repeatRule = record.repeatRule
            task.previousOccurrenceID = record.previousOccurrenceID
            task.rtmID = record.rtmID
            task.inInbox = record.inInbox
            task.inboxRowID = record.inboxRowID
            context.insert(task)
            task.tags = record.tags.map { name in
                if let tag = tagsByName[name] { return tag }
                let tag = Tag(name: name)
                context.insert(tag)
                tagsByName[name] = tag
                return tag
            }
            for noteRecord in record.notes {
                let note = Note(body: noteRecord.body, createdAt: noteRecord.createdAt)
                note.id = noteRecord.id
                context.insert(note)
                note.task = task
            }
            task.modifiedAt = record.modifiedAt
        }
        try context.save()
    }
}
