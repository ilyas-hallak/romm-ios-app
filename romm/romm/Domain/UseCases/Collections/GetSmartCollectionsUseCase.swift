//
//  GetSmartCollectionsUseCase.swift
//  romm
//

import Foundation

class GetSmartCollectionsUseCase {
    private let collectionsRepository: PCollectionsRepository

    init(collectionsRepository: PCollectionsRepository) {
        self.collectionsRepository = collectionsRepository
    }

    func execute() async throws -> [Collection] {
        try await collectionsRepository.getSmartCollections()
    }
}
