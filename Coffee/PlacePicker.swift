import MapKit
import SwiftUI

/// Sets an office or home the way iOS sets a Focus location: search an address or place (or take
/// Current Location), then drag the map to move the centre and size the circle with the slider.
struct PlacePicker: View {
    let title: String
    let save: (Place) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = PlaceSearch()
    @State private var draft: Place?
    @State private var camera: MapCameraPosition = .automatic
    @State private var finding = false
    // Open search hides the Save button: picking a result closes it.
    @State private var searching = false

    init(title: String, place: Place?, save: @escaping (Place) -> Void) {
        self.title = title
        self.save = save
        _draft = State(initialValue: place)
        if let place { _camera = State(initialValue: Self.framing(place)) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                List {
                    if search.query.isEmpty {
                        Button {
                            finding = true
                            Task {
                                if let here = await PlaceWatcher.here() {
                                    pick(Place(name: "Current Location", latitude: here.latitude, longitude: here.longitude))
                                }
                                finding = false
                            }
                        } label: {
                            Label(finding ? "Finding you…" : "Current Location", systemImage: "location.fill")
                        }
                        .disabled(finding)
                        if let draft, !draft.name.isEmpty {
                            Label(draft.name, systemImage: "checkmark").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(search.results, id: \.self) { result in
                        Button {
                            Task { if let place = await search.place(for: result) { pick(place) } }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(result.title).foregroundStyle(.primary)
                                if !result.subtitle.isEmpty {
                                    Text(result.subtitle).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                if draft != nil { editor }
            }
            .searchable(text: $search.query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search or Enter Address")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let draft { save(draft) }
                        dismiss()
                    }
                    .disabled(draft == nil)
                }
            }
        }
    }

    /// The map with its fixed pin: dragging the map moves the centre under it.
    private var editor: some View {
        VStack(spacing: 0) {
            Text("Coffee notices when you leave this circle.")
                .font(.footnote).foregroundStyle(.secondary).padding(8)
            Map(position: $camera) {
                if let draft {
                    MapCircle(center: CLLocationCoordinate2D(latitude: draft.latitude, longitude: draft.longitude),
                              radius: draft.radius)
                        .foregroundStyle(.blue.opacity(0.15))
                        .stroke(.blue, lineWidth: 3)
                }
            }
            .onMapCameraChange(frequency: .continuous) { context in
                draft?.latitude = context.region.center.latitude
                draft?.longitude = context.region.center.longitude
            }
            .overlay {
                Image(systemName: "mappin.circle.fill")
                    .font(.title).foregroundStyle(.white, .red)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                Slider(value: radius, in: Place.radii) {
                    Text("Circle size")
                } onEditingChanged: { editing in
                    if !editing, let draft { camera = Self.framing(draft) }
                }
                .padding()
                .background(.regularMaterial, in: .capsule)
                .padding()
            }
            .frame(height: 380)
        }
    }

    private var radius: Binding<Double> {
        Binding { draft?.radius ?? 150 } set: { draft?.radius = $0 }
    }

    private func pick(_ place: Place) {
        var place = place
        if let draft { place.radius = draft.radius }
        draft = place
        camera = Self.framing(place)
        search.query = ""
        searching = false
    }

    /// The camera that shows the whole circle with some room around it.
    private static func framing(_ place: Place) -> MapCameraPosition {
        .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                          distance: place.radius * 7))
    }
}

/// Apple Maps' suggestions as you type, and the place a chosen suggestion points to.
@MainActor @Observable final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    var query = "" { didSet { completer.queryFragment = query } }
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.resultTypes = [.address, .pointOfInterest]
        completer.delegate = self
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { results = query.isEmpty ? [] : self.completer.results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { results = [] }
    }

    func place(for completion: MKLocalSearchCompletion) async -> Place? {
        guard let item = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start().mapItems.first
        else { return nil }
        let at = item.location.coordinate
        return Place(name: completion.title, latitude: at.latitude, longitude: at.longitude)
    }
}
