import Foundation

/// Слияние двух версий доски или карточки — общие правила для импорта
/// бэкапа ("Add to My Thoughts") и для конфликтов синка с iCloud.
///
/// Карточка сливается по группам полей (см. Card): для content, geometry и
/// meta независимо побеждает версия с более поздней *ModifiedAt. Так правка
/// текста в одной версии и перемещение в другой не теряют друг друга. При
/// равенстве побеждает `base` (локальная версия).
///
/// Замок (защита Space, Spoiler/Lock) делит время правки с именем и тегом, поэтому
/// переименование на Mac, который о замке ещё не знал, выглядит новее самого замка.
/// Если вместе с замком отличается и другое поле — замок остаётся; снятие замка само по
/// себе — решение пользователя. Оставленный замок получает время новее обеих версий
/// (`lockWins`), чтобы дойти и до остальных Mac.
enum BoardMerger {
    private static func lockWins(over date: Date) -> Date { date.addingTimeInterval(0.001) }

    private static func lockLevel(_ mode: String) -> Int {
        switch CardPrivacyMode(rawValue: mode) {
        case .some(.none): 0
        case .spoiler: 1
        case .lock, nil: 2
        }
    }

    /// - Parameter keepLocks: импорт и первое включение синка — замок этого Mac остаётся всегда.
    static func merge(_ base: CardRecord, _ other: CardRecord, keepLocks: Bool = false) -> CardRecord {
        var result = base

        if other.contentModifiedAt > base.contentModifiedAt {
            result.text = other.text
            result.contentModifiedAt = other.contentModifiedAt
        }
        if other.geometryModifiedAt > base.geometryModifiedAt {
            result.x = other.x
            result.y = other.y
            result.width = other.width
            result.height = other.height
            result.raisedAt = other.raisedAt
            result.geometryModifiedAt = other.geometryModifiedAt
        }
        if other.metaModifiedAt > base.metaModifiedAt {
            result.workspaceSlot = other.workspaceSlot
            result.tagColor = other.tagColor
            result.privacyMode = other.privacyMode
            result.isAIGenerated = other.isAIGenerated
            result.metaModifiedAt = other.metaModifiedAt
        }
        let otherWins = other.metaModifiedAt > base.metaModifiedAt
        let loser = otherWins ? base : other
        let isUnrelatedEdit = base.workspaceSlot != other.workspaceSlot || base.tagColor != other.tagColor
        if lockLevel(loser.privacyMode) > lockLevel(result.privacyMode), keepLocks ? otherWins : isUnrelatedEdit {
            result.privacyMode = loser.privacyMode
            result.metaModifiedAt = lockWins(over: result.metaModifiedAt)
        }
        return result
    }

    /// - Parameter keepProtection: true при импорте бэкапа — Space, защищённый
    ///   хоть в одной из версий, остаётся защищённым: импорт не должен
    ///   молча снимать Space Lock. При синке (false) побеждает более
    ///   новое решение пользователя, в том числе снятие защиты.
    static func merge(_ base: WorkspaceRecord, _ other: WorkspaceRecord, keepProtection: Bool) -> WorkspaceRecord {
        var result = other.modifiedAt > base.modifiedAt ? other : base

        // Своё имя всегда лучше дефолтного "Space N", даже если дефолтное новее.
        let baseIsDefault = base.name == Workspace.defaultName(forSlot: base.slot)
        let otherIsDefault = other.name == Workspace.defaultName(forSlot: other.slot)
        if baseIsDefault && !otherIsDefault {
            result.name = other.name
        } else if otherIsDefault && !baseIsDefault {
            result.name = base.name
        }

        if keepProtection {
            result.isProtected = base.isProtected || other.isProtected
        } else if base.name != other.name, base.isProtected != other.isProtected {
            result.isProtected = true
        }
        let winner = other.modifiedAt > base.modifiedAt ? other : base
        if result.isProtected, !winner.isProtected {
            result.modifiedAt = lockWins(over: winner.modifiedAt)
        }
        return result
    }

    /// Карточка не уходит из защищённого Space в открытый без ведома владельца.
    static func keepingSlot(of local: CardRecord, in merged: CardRecord, protectedSlots: Set<Int>) -> CardRecord {
        guard protectedSlots.contains(local.workspaceSlot), !protectedSlots.contains(merged.workspaceSlot) else { return merged }
        var result = merged
        result.workspaceSlot = local.workspaceSlot
        result.metaModifiedAt = lockWins(over: merged.metaModifiedAt)
        return result
    }

    /// Объединение досок по ID карточек и слотам Spaces — "Add to My
    /// Thoughts" при импорте. Карточки есть только в одной версии —
    /// остаются; есть в обеих — сливаются по группам.
    static func merge(local: BoardSnapshot, incoming: BoardSnapshot) -> BoardSnapshot {
        var workspaces = Dictionary(local.workspaces.map { ($0.slot, $0) }, uniquingKeysWith: { first, _ in first })
        for workspace in incoming.workspaces {
            if let existing = workspaces[workspace.slot] {
                workspaces[workspace.slot] = merge(existing, workspace, keepProtection: true)
            } else {
                workspaces[workspace.slot] = workspace
            }
        }

        let protectedSlots = Set(workspaces.values.filter(\.isProtected).map(\.slot))
        var cards = Dictionary(local.cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for card in incoming.cards {
            if let existing = cards[card.id] {
                cards[card.id] = keepingSlot(of: existing, in: merge(existing, card, keepLocks: true), protectedSlots: protectedSlots)
            } else {
                cards[card.id] = card
            }
        }

        return BoardSnapshot(
            workspaces: workspaces.values.sorted { $0.slot < $1.slot },
            cards: Array(cards.values)
        )
    }
}
