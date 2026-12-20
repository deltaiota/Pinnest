//
//  ShareViewController.swift
//  Pin with Pinnest
//

import AppKit
import ImageIO
import UniformTypeIdentifiers

final class ShareViewController: NSViewController {
    private var hasStarted = false

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard !hasStarted else { return }
        hasStarted = true

        Task {
            await deliverImagesToPinnest()
        }
    }

    private func deliverImagesToPinnest() async {
        guard let extensionContext else { return }

        do {
            let providers = imageProviders(from: extensionContext.inputItems)
            guard !providers.isEmpty else {
                throw ShareError.noImages
            }

            let stagingDirectory = try makeStagingDirectory()
            var stagedURLs: [URL] = []
            stagedURLs.reserveCapacity(providers.count)

            for provider in providers {
                if let stagedURL = await stageImage(from: provider, in: stagingDirectory) {
                    stagedURLs.append(stagedURL)
                }
            }

            guard !stagedURLs.isEmpty else {
                throw ShareError.couldNotReadImages
            }

            let applicationURL = try containingApplicationURL()
            try await open(stagedURLs, with: applicationURL)
            extensionContext.completeRequest(returningItems: nil, completionHandler: nil)
        } catch {
            extensionContext.cancelRequest(withError: error)
        }
    }

    private func imageProviders(from inputItems: [Any]) -> [NSItemProvider] {
        inputItems
            .compactMap { $0 as? NSExtensionItem }
            .flatMap { $0.attachments ?? [] }
            .filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
    }

    private func makeStagingDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PinWithPinnest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func stageImage(from provider: NSItemProvider, in directory: URL) async -> URL? {
        // A generic public.image representation can be an archived NSImage, not a file.
        let typeIdentifier = provider.registeredTypeIdentifiers.first {
            UTType($0)?.isSubtype(of: .image) == true
        } ?? UTType.image.identifier
        if typeIdentifier == UTType.image.identifier,
           let url = await stageImageObject(from: provider, in: directory)
        {
            return url
        }

        if let fileURL = await stageFileRepresentation(
            from: provider,
            typeIdentifier: typeIdentifier,
            in: directory
        ) {
            return fileURL
        }

        if let dataURL = await stageDataRepresentation(
            from: provider,
            typeIdentifier: typeIdentifier,
            in: directory
        ) {
            return dataURL
        }

        guard typeIdentifier != UTType.image.identifier else { return nil }
        return await stageImageObject(from: provider, in: directory)
    }

    private func stageFileRepresentation(
        from provider: NSItemProvider,
        typeIdentifier: String,
        in directory: URL
    ) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { sourceURL, _ in
                guard let sourceURL,
                      let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
                      let destinationURL = Self.imageURL(for: source, in: directory)
                else {
                    continuation.resume(returning: nil)
                    return
                }

                do {
                    try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
                    continuation.resume(returning: destinationURL)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func stageDataRepresentation(
        from provider: NSItemProvider,
        typeIdentifier: String,
        in directory: URL
    ) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, _ in
                guard let data else {
                    continuation.resume(returning: nil)
                    return
                }

                if let source = CGImageSourceCreateWithData(data as CFData, nil),
                   let url = Self.imageURL(for: source, in: directory)
                {
                    continuation.resume(returning: Self.write(data, to: url))
                } else if data.starts(with: "bplist".utf8),
                          let image = try? NSKeyedUnarchiver.unarchivedObject(
                              ofClass: NSImage.self,
                              from: data
                          )
                {
                    continuation.resume(returning: Self.stage(image, in: directory))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func stageImageObject(from provider: NSItemProvider, in directory: URL) async -> URL? {
        guard provider.canLoadObject(ofClass: NSImage.self) else { return nil }

        return await withCheckedContinuation { continuation in
            provider.loadObject(ofClass: NSImage.self) { object, _ in
                continuation.resume(returning: (object as? NSImage).flatMap { Self.stage($0, in: directory) })
            }
        }
    }

    private nonisolated static func imageURL(for source: CGImageSource, in directory: URL) -> URL? {
        guard let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String), type.conforms(to: .image),
              let suffix = type.preferredFilenameExtension,
              CGImageSourceGetCount(source) > 0 else { return nil }
        return directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(suffix)
    }

    private nonisolated static func stage(_ image: NSImage, in directory: URL) -> URL? {
        guard let data = image.tiffRepresentation else { return nil }
        return write(
            data,
            to: directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("tiff")
        )
    }

    private nonisolated static func write(_ data: Data, to url: URL) -> URL? {
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    private func containingApplicationURL() throws -> URL {
        var candidate = Bundle.main.bundleURL.deletingLastPathComponent()

        while candidate.path != "/" {
            let isContainingApplication = candidate.pathExtension == "app" &&
                Bundle(url: candidate)?.bundleIdentifier == "d.iota.Pinnest"
            if isContainingApplication {
                return candidate
            }
            candidate.deleteLastPathComponent()
        }

        throw ShareError.containingApplicationNotFound
    }

    private func open(_ urls: [URL], with applicationURL: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            NSWorkspace.shared.open(
                urls,
                withApplicationAt: applicationURL,
                configuration: configuration
            ) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }
}

private enum ShareError: LocalizedError {
    case noImages
    case couldNotReadImages
    case containingApplicationNotFound

    nonisolated var errorDescription: String? {
        switch self {
        case .noImages:
            "No image attachments were supplied."
        case .couldNotReadImages:
            "The shared images could not be read."
        case .containingApplicationNotFound:
            "The containing Pinnest application could not be found."
        }
    }
}
