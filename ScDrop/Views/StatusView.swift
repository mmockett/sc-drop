import SwiftUI
import UniformTypeIdentifiers

struct StatusView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var auth: SoundCloudAuth
    @EnvironmentObject private var coordinator: UploadCoordinator

    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            header
            dropZone
                .layoutPriority(1)
            settingsRow
            Divider()
            uploadsList
            footer
        }
        .padding(20)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image("AppGlyph")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
            Text("SC Drop is ready")
                .font(.title2).bold()
            Spacer()
            Label("Connected", systemImage: "checkmark.seal.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.green)
                .font(.callout)
        }
    }

    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.4),
                    style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                )
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.04))
                )
            VStack(spacing: 8) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 38))
                Text("Drop audio here, or onto the dock icon")
                    .font(.headline)
                Text(AllowedFileTypes.displaySummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
        .frame(minHeight: 140)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var settingsRow: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sharing").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { settings.sharing },
                    set: { settings.sharing = $0 }
                )) {
                    ForEach(SharingMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Naming").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { settings.nameStrategy },
                    set: { settings.nameStrategy = $0 }
                )) {
                    ForEach(NameStrategy.allCases) { strat in
                        Text(strat.label).tag(strat)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
        }
    }

    private var uploadsList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Recent uploads").font(.headline)
            Group {
                if coordinator.activeUploads.isEmpty {
                    emptyUploadsState
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(coordinator.activeUploads.reversed()) { item in
                                uploadRow(item)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .frame(height: 110)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var emptyUploadsState: some View {
        HStack {
            Spacer()
            Text("Drop a file to upload your first track")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxHeight: .infinity)
    }

    private func uploadRow(_ item: UploadCoordinator.ActiveUpload) -> some View {
        HStack(alignment: .top, spacing: 8) {
            statusIcon(for: item.status)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if item.title != item.filename {
                    Text(item.filename)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            switch item.status {
            case .uploading:
                ProgressView().controlSize(.small)
            case .succeeded(let url):
                if let url, let parsed = URL(string: url) {
                    Link("Open", destination: parsed).font(.callout)
                }
            case .failed(let message):
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 220, alignment: .trailing)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Sign out") {
                auth.signOut()
                settings.isOnboarded = false
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            Spacer()
            Text("Drop on the dock icon any time")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func statusIcon(for status: UploadCoordinator.ActiveUpload.Status) -> some View {
        switch status {
        case .uploading:
            Image(systemName: "arrow.up.circle").foregroundStyle(.tint)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let identifier = UTType.fileURL.identifier
        let collected = NSMutableArray()
        let group = DispatchGroup()
        for provider in providers where provider.hasItemConformingToTypeIdentifier(identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil),
                   url.isFileURL {
                    collected.add(url)
                } else if let url = item as? URL, url.isFileURL {
                    collected.add(url)
                }
            }
        }
        group.notify(queue: .main) {
            let urls = (collected as? [URL]) ?? []
            UploadCoordinator.shared.enqueue(urls)
        }
        return true
    }
}
