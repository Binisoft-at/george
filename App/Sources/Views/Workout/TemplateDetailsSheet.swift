import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// A template's details – name, focus, kind, program, priority, colour, usual days and tags – out of
/// the page's way: its hero shows them, its title (or ⋯ → Edit Details) opens this sheet.
struct TemplateDetailsSheet: View {
    @Bindable var template: WorkoutTemplate
    @Environment(GeorgeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Program.sortIndex) private var programs: [Program]

    var body: some View {
        NavigationStack {
            GroundedForm {
                Section {
                    // A prompt as well as the title: the Mac's grouped form shows the title as a label.
                    TextField("Name", text: $template.name, prompt: Text("Name (e.g. UPPER)"))
                        .font(.title2.weight(.bold))
                    TextField("Focus", text: $template.subtitle, prompt: Text("Focus (e.g. UPPER BODY + SHOULDER/WRIST HEALTH)"), axis: .vertical)
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                }
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            kindMenu
                            programMenu
                            priorityMenu
                            colorMenu
                        }
                    }
                }
                Section("Usual Days") {
                    WeekdayPicker(selection: Binding(get: { template.scheduleDays }, set: { template.scheduleDays = $0; store.save() }))
                }
                Section("Tags") {
                    TagEditor(tags: Binding(get: { template.tags }, set: { template.tags = $0; store.save() }))
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Details")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .macSheet(width: 480, height: 520)
        // The name and focus are typed straight into the template: one save (and refresh of the lists
        // and Today) when the sheet goes, however it was closed.
        .onDisappear { store.save() }
    }

    private var kindMenu: some View {
        Menu {
            ForEach(WorkoutKind.presets) { kind in
                Button {
                    template.kind = kind
                    store.save()
                } label: { Label(kind.displayName, systemImage: kind.symbol) }
            }
        } label: {
            KindBadge(kind: template.kind, compact: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }

    private var programMenu: some View {
        Menu {
            ForEach(programs) { program in
                Button {
                    store.move([template], to: program)
                } label: { Label(program.name, systemImage: program.symbol) }
            }
        } label: {
            Chip(text: template.program?.name ?? "No Program", systemImage: "folder", tint: template.program.map { Color(hex: $0.colorHex) } ?? .secondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }

    private var priorityMenu: some View {
        Menu {
            ForEach(Priority.allCases) { priority in
                Button {
                    template.priority = priority
                    store.save()
                } label: { Label(priority.displayName, systemImage: priority.symbol) }
            }
        } label: {
            Chip(text: template.priority == .none ? "Priority" : template.priority.displayName, systemImage: template.priority.symbol, tint: template.priority.color)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }

    private var colorMenu: some View {
        Menu {
            Button("Default (\(template.kind.displayName))") { template.colorHex = nil; store.save() }
            ForEach(colorChoices, id: \.self) { hex in
                Button {
                    template.colorHex = hex
                    store.save()
                } label: {
                    Label(colorNames[hex] ?? hex, systemImage: template.colorHex == hex ? "checkmark.circle.fill" : "circle.fill")
                }
            }
        } label: {
            Chip(text: "Color", systemImage: "paintpalette", tint: Color(hex: template.displayColorHex))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }
}

/// Mon–Sun toggles for a template's usual days: chosen days inverted (`Tone.selected`, the accent
/// stays the action), each a full 44-pt target.
struct WeekdayPicker: View {
    @Binding var selection: [Int]
    private let order = [2, 3, 4, 5, 6, 7, 1]
    private let letters = ["", "S", "M", "T", "W", "T", "F", "S"]
    @ScaledMetric(relativeTo: .caption) private var circle: CGFloat = 32

    var body: some View {
        // Capped, so seven days still fit one row at the largest text sizes.
        let side = min(circle, 40)
        HStack(spacing: 0) {
            ForEach(order, id: \.self) { day in
                let isOn = selection.contains(day)
                Button {
                    if isOn { selection.removeAll { $0 == day } } else { selection.append(day) }
                } label: {
                    Text(letters[day])
                        .font(.caption.weight(.bold))
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(isOn ? Tone.selectedLabel : Ink.secondary)
                        .frame(width: side, height: side)
                        .background(Circle().fill(isOn ? Tone.selected : Ground.raised))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(isOn ? 0 : 0.08), lineWidth: 1))
                        // The circle stays compact; the hit area is a full 44 pt.
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Read out as "Monday, selected" – not seven times the group's label.
                .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Usual training days")
    }
}
