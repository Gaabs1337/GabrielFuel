import SwiftUI
import SwiftData
import PhotosUI

/// Editable serving-option list shared by NewFoodItemView and FoodItemDetailView.
/// The base unit (g/ml, gramEquivalent 1) is implicit and not shown here — this
/// edits only the *named* servings beyond the base. A checkmark marks which named
/// serving is the default (nil ⇒ the base unit is the default).
struct ServingOptionEditor: View {
    let baseUnit: String
    /// Named servings only (base unit excluded). gramEquivalent is the exact grams/ml.
    @Binding var servingOptions: [ServingOption]
    /// Index into `servingOptions` marked as default; nil ⇒ base unit is default.
    @Binding var defaultNamedIndex: Int?

    /// Preset unit names offered by "+ Einheit".
    private let presets = ["Portion", "Stück", "Glas", "Tasse", "EL", "TL", "Handvoll"]

    var body: some View {
        Section("Einheiten") {
            HStack {
                Text(baseUnit)
                    .font(.appBody).foregroundStyle(Color.textPrimary)
                Spacer()
                Text("Basis (1 \(baseUnit))")
                    .font(.appCaption).foregroundStyle(Color.textTertiary)
                defaultMarker(isDefault: defaultNamedIndex == nil) {
                    defaultNamedIndex = nil
                }
            }

            ForEach($servingOptions) { $option in
                let index = servingOptions.firstIndex(where: { $0.id == option.id })
                HStack {
                    TextField("Einheit", text: $option.name)
                        .font(.appBody).foregroundStyle(Color.textPrimary)
                    Spacer()
                    TextField("Gramm", value: $option.gramEquivalent, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 70)
                        .font(.appNumericSm).foregroundStyle(Color.textPrimary)
                    Text(baseUnit)
                        .font(.appCaption).foregroundStyle(Color.textSecondary)
                    defaultMarker(isDefault: index != nil && defaultNamedIndex == index) {
                        defaultNamedIndex = index
                    }
                }
            }
            .onDelete { offsets in
                deleteOptions(at: offsets)
            }

            Menu {
                ForEach(presets, id: \.self) { preset in
                    Button(preset) { addOption(named: preset) }
                }
            } label: {
                Label("Einheit hinzufügen", systemImage: "plus.circle")
                    .foregroundStyle(Color.seaGlass)
            }
        }
    }

    @ViewBuilder
    private func defaultMarker(isDefault: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isDefault ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isDefault ? Color.seaGlass : Color.textTertiary)
        }
        .buttonStyle(.plain)
    }

    private func addOption(named name: String) {
        servingOptions.append(ServingOption(name: name, gramEquivalent: 0))
        // First added named serving becomes the default for convenience.
        if defaultNamedIndex == nil { defaultNamedIndex = servingOptions.count - 1 }
    }

    private func deleteOptions(at offsets: IndexSet) {
        // Resolve which option is currently default before mutating.
        let currentDefault = defaultNamedIndex
        servingOptions.remove(atOffsets: offsets)
        if let d = currentDefault {
            if offsets.contains(d) {
                defaultNamedIndex = servingOptions.isEmpty ? nil : 0
            } else {
                // Shift default index down by the number of removed entries before it.
                let removedBefore = offsets.filter { $0 < d }.count
                defaultNamedIndex = d - removedBefore
            }
        }
    }
}

struct NewFoodItemView: View {
    let onCreate: (FoodItem) -> Void
    let initialBarcode: String?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var caloriesPer100Text: String = ""
    @State private var baseUnit: String = "g"
    @State private var proteinPer100Text: String = ""
    @State private var carbsPer100Text: String = ""
    @State private var fatPer100Text: String = ""
    @State private var sugarPer100Text: String = ""
    @State private var fiberPer100Text: String = ""
    @State private var saltPer100Text: String = ""
    @State private var servingOptions: [ServingOption] = []
    @State private var defaultNamedIndex: Int? = nil
    @State private var persistenceError: String?
    @State private var showLabelCamera = false
    @State private var labelPhotoItem: PhotosPickerItem?
    @State private var isScanningLabel = false
    @State private var labelScanMessage: String?
    /// Saved with the food so the next scan of this package finds it directly.
    @State private var barcode: String?
    @State private var showBarcodeScanner = false
    @State private var barcodeScannerActive = true

    /// Opens the label camera (or photo picker) right away.
    private let startWithLabelScan: Bool
    @State private var didAutoStartLabelScan = false
    @State private var showLabelPhotoPicker = false

    init(
        initialName: String = "",
        initialBarcode: String? = nil,
        startWithLabelScan: Bool = false,
        onCreate: @escaping (FoodItem) -> Void
    ) {
        self.onCreate = onCreate
        self.startWithLabelScan = startWithLabelScan
        self.initialBarcode = initialBarcode
        self._name = State(initialValue: initialName)
        self._barcode = State(initialValue: initialBarcode)
    }

    /// Parses a decimal-pad string, tolerating the German "," separator. On a
    /// German locale the decimal pad emits ","; plain `Double("1,5")` is nil, so
    /// "Speichern" would stay disabled (kcal) or macros would be silently dropped.
    private func parseDecimal(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "."))
    }

    private var isValid: Bool {
        let optionalTexts = [proteinPer100Text, carbsPer100Text, fatPer100Text,
                             sugarPer100Text, fiberPer100Text, saltPer100Text]
        guard let calories = parseDecimal(caloriesPer100Text) else { return false }
        let sugar = parseDecimal(sugarPer100Text)
        let carbs = parseDecimal(carbsPer100Text)
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && calories.isFinite && calories >= 0
            && optionalTexts.allSatisfy { text in
                text.isEmpty || parseDecimal(text).map { $0.isFinite && $0 >= 0 && $0 <= 100 } == true
            }
            && (sugar.map { value in carbs.map { value <= $0 } ?? true } ?? true)
            && servingOptions.allSatisfy {
                !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && $0.gramEquivalent.isFinite && $0.gramEquivalent > 0
            }
    }

    /// Index into the final `servingOptions` (base auto-prepended at 0) to mark default.
    private var chosenDefaultIndex: Int {
        guard let named = defaultNamedIndex else { return 0 }
        return named + 1  // +1 for the auto-prepended base unit
    }

    /// "Nährwerttabelle fotografieren": fills the fields from a photo, on device.
    private var labelScanSection: some View {
        Section {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    showLabelCamera = true
                } label: {
                    Label("Nährwerttabelle fotografieren", systemImage: "camera.viewfinder")
                }
                .accessibilityIdentifier("newFood.scanLabel.camera")
            }
            PhotosPicker(selection: $labelPhotoItem, matching: .images) {
                Label("Foto der Tabelle auswählen", systemImage: "photo.on.rectangle")
            }
            .accessibilityIdentifier("newFood.scanLabel.photo")
            if isScanningLabel {
                HStack(spacing: AppSpacing.xs) {
                    ProgressView()
                    Text("Tabelle wird gelesen …").foregroundStyle(Color.textSecondary)
                }
            } else if let labelScanMessage {
                Text(labelScanMessage)
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityIdentifier("newFood.scanLabel.result")
            }
        } footer: {
            Text("Die Werte pro 100 g werden auf dem iPhone erkannt und eingetragen. Bitte kurz prüfen.")
        }
        .disabled(isScanningLabel)
        .photosPicker(isPresented: $showLabelPhotoPicker, selection: $labelPhotoItem, matching: .images)
        .onAppear {
            guard startWithLabelScan, !didAutoStartLabelScan else { return }
            didAutoStartLabelScan = true
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                showLabelCamera = true
            } else {
                showLabelPhotoPicker = true   // simulator / no camera
            }
        }
        .fullScreenCover(isPresented: $showLabelCamera) {
            CameraPhotoPicker { image in
                Task { await applyLabelScan(image) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: labelPhotoItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                labelPhotoItem = nil
                guard let data, let image = UIImage(data: data) else {
                    labelScanMessage = "Das Foto konnte nicht geladen werden."
                    return
                }
                await applyLabelScan(image)
            }
        }
    }

    /// Links the package's barcode, so this food comes up on the next scan instead
    /// of "Produkt nicht gefunden" — no second photo of the table needed.
    private var barcodeSection: some View {
        Section {
            if let barcode {
                HStack {
                    Label(barcode, systemImage: "barcode")
                        .monospacedDigit()
                        .accessibilityIdentifier("newFood.barcode.value")
                    Spacer()
                    Button("Entfernen", role: .destructive) { self.barcode = nil }
                        .buttonStyle(.borderless)
                        .font(.appCaption.weight(.semibold))
                }
                // A scanned code OFF didn't know: one tap to add it for everyone,
                // so the next scan (by anyone) finds it.
                if let url = URL(string: "https://world.openfoodfacts.org/cgi/product.pl?type=add&code=\(barcode)") {
                    Link(destination: url) {
                        Label("Bei OpenFoodFacts für alle ergänzen", systemImage: "globe.europe.africa")
                    }
                    .accessibilityIdentifier("newFood.barcode.contribute")
                }
            } else {
                Button {
                    barcodeScannerActive = true
                    showBarcodeScanner = true
                } label: {
                    Label("Barcode der Packung scannen", systemImage: "barcode.viewfinder")
                }
                .accessibilityIdentifier("newFood.barcode.scan")
            }
        } header: {
            Text("Barcode")
        } footer: {
            Text(barcode == nil
                 ? "Optional: Mit Barcode findest du das Lebensmittel beim nächsten Scan sofort wieder."
                 : "Beim nächsten Scan dieser Packung wird das Lebensmittel direkt erkannt.")
        }
        .sheet(isPresented: $showBarcodeScanner) {
            BarcodeScannerView(
                onScan: { code in
                    barcode = code
                    barcodeScannerActive = false
                    showBarcodeScanner = false
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                },
                isActive: $barcodeScannerActive
            )
        }
    }

    @MainActor
    private func applyLabelScan(_ image: UIImage) async {
        isScanningLabel = true
        let scanned = await NutritionLabelScanner.scan(image)
        isScanningLabel = false
        guard scanned.foundCount > 0 else {
            labelScanMessage = "Keine Nährwerte erkannt. Fotografiere die Tabelle gerade und gut beleuchtet."
            return
        }
        func text(_ value: Double?) -> String? {
            value.map { $0 == $0.rounded() ? String(Int($0)) : String(format: "%g", $0).replacingOccurrences(of: ".", with: ",") }
        }
        if let v = text(scanned.calories.map { Energy.useKJ ? Energy.value($0).rounded() : $0 }) { caloriesPer100Text = v }
        if let v = text(scanned.protein) { proteinPer100Text = v }
        if let v = text(scanned.carbs) { carbsPer100Text = v }
        if let v = text(scanned.fat) { fatPer100Text = v }
        if let v = text(scanned.sugar) { sugarPer100Text = v }
        if let v = text(scanned.fiber) { fiberPer100Text = v }
        if let v = text(scanned.salt) { saltPer100Text = v }
        if scanned.isLiquid { baseUnit = "ml" }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        var message = scanned.foundCount == 1
            ? "1 Wert übernommen."
            : "\(scanned.foundCount) Werte übernommen."
        let missing = scanned.missingNames.filter { !(scanned.caloriesEstimated && $0 == "Kalorien") }
        if !missing.isEmpty { message += " Nicht erkannt: \(missing.joined(separator: ", "))." }
        if scanned.caloriesEstimated { message += " Kalorien aus den Makros berechnet." }
        if scanned.looksInconsistent {
            message += " Kalorien und Makros passen nicht zusammen, bitte genau prüfen."
        } else {
            message += " Bitte kurz prüfen."
        }
        labelScanMessage = message
    }

    var body: some View {
        NavigationStack {
            Form {
                labelScanSection
                barcodeSection
                Section("Pflichtangaben") {
                    TextField("Name", text: $name)
                    Picker("Basiseinheit", selection: $baseUnit) {
                        Text("g").tag("g")
                        Text("ml").tag("ml")
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        TextField("Kalorien pro 100 \(baseUnit)", text: $caloriesPer100Text)
                            .keyboardType(.decimalPad)
                        Text(Energy.unit).foregroundStyle(Color.textSecondary)
                    }
                }
                Section("Makros pro 100 \(baseUnit) (optional)") {
                    HStack {
                        TextField("Protein", text: $proteinPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Kohlenhydrate", text: $carbsPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Fett", text: $fatPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                }
                Section("Weitere Nährwerte pro 100 \(baseUnit) (optional)") {
                    HStack {
                        TextField("Zucker", text: $sugarPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Ballaststoffe", text: $fiberPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                    HStack {
                        TextField("Salz", text: $saltPer100Text).keyboardType(.decimalPad)
                        Text("g").foregroundStyle(Color.textSecondary)
                    }
                }
                ServingOptionEditor(
                    baseUnit: baseUnit,
                    servingOptions: $servingOptions,
                    defaultNamedIndex: $defaultNamedIndex
                )
            }
            .themedForm()
            .navigationTitle("Lebensmittel")
            .navigationBarTitleDisplayMode(.inline)
            .decimalKeyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        guard isValid else { return }
                        let item = FoodItem(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            caloriesPer100: parseDecimal(caloriesPer100Text).map(Energy.kcal(fromInput:)) ?? 0,
                            baseUnit: baseUnit,
                            proteinPer100: parseDecimal(proteinPer100Text),
                            carbsPer100: parseDecimal(carbsPer100Text),
                            fatPer100: parseDecimal(fatPer100Text),
                            sugarPer100: parseDecimal(sugarPer100Text),
                            fiberPer100: parseDecimal(fiberPer100Text),
                            saltPer100: parseDecimal(saltPer100Text),
                            servingOptions: servingOptions,   // base unit auto-prepended by FoodItem.init
                            defaultServingIndex: chosenDefaultIndex,
                            barcode: barcode,
                            source: .manual
                        )
                        // One barcode, one food: the scan returns the first match, so
                        // an older food holding this code would keep winning.
                        if let code = barcode {
                            let holders = (try? modelContext.fetch(FetchDescriptor<FoodItem>(
                                predicate: #Predicate { $0.barcode == code }
                            ))) ?? []
                            holders.forEach { $0.barcode = nil }
                        }
                        modelContext.insert(item)
                        do {
                            try modelContext.save()
                        } catch {
                            modelContext.rollback()
                            persistenceError = error.localizedDescription
                            return
                        }
                        dismiss()
                        onCreate(item)
                    }
                    .disabled(!isValid)
                }
            }
            .alert("Lebensmittel konnte nicht gespeichert werden", isPresented: Binding(
                get: { persistenceError != nil },
                set: { if !$0 { persistenceError = nil } }
            )) {
                Button("OK", role: .cancel) { persistenceError = nil }
            } message: {
                Text(persistenceError ?? "Bitte versuche es erneut.")
            }
        }
    }
}

/// Minimal camera wrapper for a single still photo.
struct CameraPhotoPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPhotoPicker
        init(_ parent: CameraPhotoPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
