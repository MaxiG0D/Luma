//
//  LumaMacCoreDataStack.swift
//  Luma macOS
//

import CoreData
import Foundation

@objcMembers
final class LumaMacCoreDataStack: NSObject {
    static let shared = LumaMacCoreDataStack()

    private static let dbName = "Limelight_macOS.sqlite"

    private lazy var managedObjectModel: NSManagedObjectModel = {
        guard let model = NSManagedObjectModel.mergedModel(from: [Bundle.main]) ?? NSManagedObjectModel.mergedModel(from: nil) else {
            fatalError("Unable to load Limelight Core Data model.")
        }
        return model
    }()

    private lazy var storeURL: URL = {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Luma", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent(Self.dbName)
    }()

    private lazy var persistentStoreCoordinator: NSPersistentStoreCoordinator? = {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: managedObjectModel)
        let options: [String: Any] = [
            NSMigratePersistentStoresAutomaticallyOption: true,
            NSInferMappingModelAutomaticallyOption: true
        ]
        do {
            try HostDisplayStoreCompatibility.prepareStore(
                at: storeURL,
                type: NSSQLiteStoreType,
                model: managedObjectModel
            )
        } catch {
            NSLog("Unable to upgrade host display settings: %@", error as NSError)
        }

        do {
            try coordinator.addPersistentStore(
                ofType: NSSQLiteStoreType,
                configurationName: nil,
                at: storeURL,
                options: options
            )
            return coordinator
        } catch {
            NSLog("Critical database error: %@", error as NSError)
            try? FileManager.default.removeItem(at: storeURL)
            do {
                try coordinator.addPersistentStore(
                    ofType: NSSQLiteStoreType,
                    configurationName: nil,
                    at: storeURL,
                    options: options
                )
                return coordinator
            } catch {
                NSLog("Failed to create fresh database: %@", error as NSError)
                return nil
            }
        }
    }()

    lazy var managedObjectContext: NSManagedObjectContext = {
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = persistentStoreCoordinator
        return context
    }()

    func saveContext() {
        saveContext(waiting: false)
    }

    func saveContextSynchronously() {
        saveContext(waiting: true)
    }

    private func saveContext(waiting: Bool) {
        let context = managedObjectContext
        let work = {
            guard context.hasChanges else { return }
            do {
                try context.save()
            } catch {
                NSLog("Critical database error while saving: %@", error as NSError)
            }
        }
        if waiting {
            context.performAndWait(work)
        } else {
            context.perform(work)
        }
    }
}
