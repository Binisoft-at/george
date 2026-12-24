#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKitCore

/// Choose the model, from the list the API gives for the owner's key (newest first).
///
/// `.menu` is a Settings row; `.list` shows every model as a row – for a chat that has no model yet.
public struct AIModelPicker: View {
    public enum Style: Sendable {
        case menu
        case list
    }

    private let service: AIService
    private let style: Style

    public init(service: AIService, style: Style = .menu) {
        self.service = service
        self.style = style
    }

    public var body: some View {
        Group {
            if service.models.isEmpty {
                emptyState
            } else {
                switch style {
                case .menu: menu
                case .list: list
                }
            }
        }
        .task {
            if service.models.isEmpty, service.hasKey { await service.refreshModels() }
        }
    }

    private var selection: Binding<String> {
        Binding(
            get: { service.selectedModelID ?? "" },
            set: { service.selectModel($0.isEmpty ? nil : $0) }
        )
    }

    private var menu: some View {
        Picker("Model", selection: selection) {
            if service.selectedModelID == nil {
                Text("Choose…").tag("")
            }
            if let id = service.selectedModelID, !service.models.contains(where: { $0.id == id }) {
                Text("\(id) (not available)").tag(id)
            }
            ForEach(service.models) { model in
                Text(model.displayName).tag(model.id)
            }
        }
        .accessibilityHint("The Claude model that answers. Newer models are listed first.")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(service.models.enumerated()), id: \.element.id) { index, model in
                Button {
                    service.selectModel(model.id)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.displayName)
                                .font(.body.weight(.medium))
                            if let created = model.createdAt {
                                Text(index == 0 ? "Newest · \(created.formatted(.dateTime.month().year()))"
                                                : created.formatted(.dateTime.month().year()))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        if model.id == service.selectedModelID {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Brand.accent)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(Color.cardBackground, in: .rect(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.id == service.selectedModelID ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if service.isLoadingModels {
            HStack(spacing: 8) {
                ProgressView()
                Text("Loading the models…").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        } else if !service.hasKey {
            Text("Add your API key first – then the models appear here.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let error = service.modelsError {
                    Text(error.message)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Button("Load Models") {
                    Task { await service.refreshModels() }
                }
            }
        }
    }
}

/// How hard the model thinks: Quick, Standard, Thorough.
public struct AIEffortPicker: View {
    private let service: AIService

    public init(service: AIService) {
        self.service = service
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Depth", selection: Binding(get: { service.effort }, set: { service.setEffort($0) })) {
                ForEach(choices) { effort in
                    Text(effort.title).tag(effort)
                }
            }
            Text(service.effort.detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
    }

    private var choices: [AIEffort] {
        var list = AIEffort.settingsChoices
        if !list.contains(service.effort) { list.append(service.effort) }
        if let model = service.selectedModel {
            list = list.filter { model.supports($0) != false || $0 == service.effort }
        }
        return list
    }
}
#endif
