import CloudKit
import Foundation
import Testing
@testable import Thoughts

/// Правило синка «правка побеждает удаление» — ошибка здесь молча теряет карточки на другом Mac.
@MainActor
struct SyncConflictTests {
    @Test func remoteDeleteLosesToLocalEdit() {
        let edited = UUID(), untouched = UUID()
        let result = CloudSyncEngine.resolveEditDeleteConflicts(
            fetchedCardIDs: [],
            deletedRecordIDs: [RecordMapping.recordID(forCard: edited), RecordMapping.recordID(forCard: untouched)],
            pending: [.saveRecord(RecordMapping.recordID(forCard: edited))]
        )
        #expect(result.deletedCards == [untouched])
        #expect(result.resurrected.isEmpty)
    }

    @Test func remoteEditUndoesLocalDelete() {
        let edited = UUID(), deletedHere = UUID()
        let editedDelete = CKSyncEngine.PendingRecordZoneChange.deleteRecord(RecordMapping.recordID(forCard: edited))
        let otherDelete = CKSyncEngine.PendingRecordZoneChange.deleteRecord(RecordMapping.recordID(forCard: deletedHere))
        let result = CloudSyncEngine.resolveEditDeleteConflicts(
            fetchedCardIDs: [edited],
            deletedRecordIDs: [],
            pending: [editedDelete, otherDelete]
        )
        #expect(result.resurrected == [editedDelete])
        #expect(result.deletedCards.isEmpty)
    }

    @Test func workspaceDeletionIsNotACardDeletion() {
        let result = CloudSyncEngine.resolveEditDeleteConflicts(
            fetchedCardIDs: [],
            deletedRecordIDs: [RecordMapping.recordID(forWorkspace: 2)],
            pending: []
        )
        #expect(result.deletedCards.isEmpty)
    }
}
