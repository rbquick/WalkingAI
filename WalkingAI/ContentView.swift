//
//  ContentViewAI.swift
//  WalkingAI
//
//  Created by Brian Quick on 2024-11-24.
//

/*
    Setting up for updating in the background
 <key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
 <string>We need your location to provide tracking functionality even when the app is in the background.</string>
 <key>NSLocationWhenInUseUsageDescription</key>
 <string>We need your location to provide tracking functionality.</string>
 <key>NSLocationAlwaysUsageDescription</key>
 <string>We need your location to provide tracking functionality even when the app is in the background.</string>
 <key>UIBackgroundModes</key>
 <array>
     <string>location</string>
 </array>

*/

import SwiftUI
import MapKit
import CoreLocation
import CoreMotion
import UIKit

@MainActor
struct MapView: UIViewRepresentable {
    @Binding var region: MKCoordinateRegion
    var locations: [CLLocation]
    var path: [CLLocationCoordinate2D] // Add a path property
    
    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.showsUserLocation = true
        mapView.delegate = context.coordinator
        return mapView
    }
    
    func updateUIView(_ uiView: MKMapView, context: Context) {
        Task { @MainActor in
            uiView.setRegion(region, animated: true)
            
            // Remove existing annotations
            uiView.removeAnnotations(uiView.annotations)
            
            // Add annotations for each location
            for (index, location) in locations.enumerated() {
                let annotation = MKPointAnnotation()
                annotation.coordinate = location.coordinate
                
                let time = DateFormatter.localizedString(from: location.timestamp, dateStyle: .none, timeStyle: .short)
                annotation.title = "Time: \(time)"
                
                if index > 0 {
                    let distance = locations[index - 1].distance(from: location)
                    annotation.subtitle = "Distance: \(String(format: "%.2f", distance)) m"
                }
                
                uiView.addAnnotation(annotation)
            }
            // Remove existing overlays
            uiView.removeOverlays(uiView.overlays)
            
            // Add polyline for the path
            if path.count > 1 {
                let polyline = MKPolyline(coordinates: path, count: path.count)
                uiView.addOverlay(polyline)
            }
            
        }
    }
    
    func makeCoordinator() -> Coordinator {
        return Coordinator(self)
    }
    
    class Coordinator: NSObject, MKMapViewDelegate {
        var parent: MapView
        
        init(_ parent: MapView) {
            self.parent = parent
        }
        
        // Customize annotation view (optional)
        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            let identifier = "LocationPin"
            var annotationView = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView
            
            if annotationView == nil {
                annotationView = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            } else {
                annotationView?.annotation = annotation
            }
            annotationView?.canShowCallout = true
            annotationView?.markerTintColor = .blue
            return annotationView
        }
        
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = .blue
                renderer.lineWidth = 3.0
                return renderer
            }
            return MKOverlayRenderer()
        }
    }
}
@MainActor
class MapViewController: ObservableObject {
    var mapView = MKMapView()
}
@MainActor
class LocationManager: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published var region: MKCoordinateRegion
    @Published var locations = [CLLocation]()
    @Published var path = [CLLocationCoordinate2D]() // Store the path as an array of coordinates
    
    @Published var metersFromHome: Double = 0
    @Published var totalDistance: Double = 0 // Track total distance traveled
    @Published var stepCount: Int = 0 // Track steps
    var errorMessage = ""
    @Published var isStationary: Bool = false // New property to indicate stationary state
    var startTime: Date = Date() // Start time
    var stopTime: Date = Date()  // Stop time
    @Published var totalTime: TimeInterval = 0.0 // Total time in seconds
    
    @Published var showAlert: Bool = false
    @Published var showAlertMessage: String = ""
    
    private var previousLocation: CLLocation? // Keep track of the previous location
    private var recentLocations: [(location: CLLocation, timestamp: Date)] = [] // Buffer of recent locations
    
    private let locationManager = CLLocationManager()
    private var trackingTimer: Timer?
    private let pedometer = CMPedometer() // Add a pedometer instance
    
    @Published var isTracking = false
    
    override init() {
        region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 42.98111634, longitude: -81.05080143), // Default to 185 Byron
            latitudinalMeters: 100.0, // 100 yards radius is ~200 meters
            longitudinalMeters: 100.0
        )
        super.init()
        locationManager.delegate = self
        locationManager.requestAlwaysAuthorization() // Request "Always" authorization
        locationManager.allowsBackgroundLocationUpdates = true // Allow updates in the background
        locationManager.pausesLocationUpdatesAutomatically = false // Prevent automatic pauses
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.requestLocation()
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        region.center = location.coordinate
        
        stopTime = Date() // Record the stop time
        totalTime = stopTime.timeIntervalSince(startTime) // Calculate the total time
        
        //        print("New location: \(location)")
        
        // calculations to determine if the device is stationary
        let now = Date()
        
        // Add the new location to the buffer
        recentLocations.append((location: location, timestamp: now))
        
        // Keep only the last 10 seconds of locations
        recentLocations = recentLocations.filter { now.timeIntervalSince($0.timestamp) <= 10 }
        
        // Calculate total movement within the recent locations
        if recentLocations.count > 1 {
            let distances = zip(recentLocations, recentLocations.dropFirst())
                .map { $0.0.location.distance(from: $0.1.location) }
            let totalRecentDistance = distances.reduce(0, +)
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "HH:mm:ss" // Use "HH:mm:ss" for 24-hour format, "hh:mm:ss a" for 12-hour format
            let timeString = dateFormatter.string(from: location.timestamp)
            print ("Total recent distance: \(String(format: "%.2f", totalRecentDistance)) \(timeString)")
            if totalRecentDistance > 9.9 {
                print("Moved")
            }
            // Check if the user is stationary
            isStationary = totalRecentDistance < 5.0  // 5 meters over 10 seconds
                                                      //                    isStationary = totalRecentDistance < 10.0 // 10 meters over 10 seconds
        }
        
        // Ensure the location is accurate and significant movement has occurred
        if let previousLocation = previousLocation {
            print("1.previousLocation = previousLocation ")
            let distance = previousLocation.distance(from: location)
            // Distance between first and the current location
            self.metersFromHome = self.locations[0].distance(from: location)
            print("2.previousLocation = previousLocation ")
            // Check if the distance exceeds the threshold and if the accuracy is acceptable
            if !self.isStationary {
                print("!self.isStationary ...")
                if distance > 5.0 && location.horizontalAccuracy < 20.0 {
                   // DispatchQueue.main.async {
                        print("1.Moved: \(String(format: "%.2f", distance)) meters, accuracy: \(String(format: "%.2f", location.horizontalAccuracy)) meters,Traveled: \(String(format: "%.2f", self.totalDistance)) meters")
                        
                    self.totalDistance += distance
                        self.previousLocation = location // Update previous location only if moved
                        self.locations.append(location)
                        self.path.append(location.coordinate) // Append the new location's coordinate to the path
                    print("1.Moved after")
                   // }
                    
                } else {
                    print("2.Moved")
//                    print("2.Moved: \(String(format: "%.2f", distance)) meters, accuracy: \(String(format: "%.2f", location.horizontalAccuracy)) meters,Traveled: \(String(format: "%.2f", totalDistance)) meters IGNORED")
                }
            }
        } else {
//            DispatchQueue.main.async {
            print("Moved else")
                self.previousLocation = location // Initialize previous location
                self.locations.append(location)
                self.totalDistance = 0
                self.stepCount = 0
//            }  // end DispatchQueue.main.async
        }
    }
    
//    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
//        print("Failed to get location: \(error.localizedDescription)")
//        // Check the error type to decide how to handle it
//        if let clError = error as? CLError {
//            switch clError.code {
//                case .locationUnknown:
//                    // Retry after a brief delay when the location is temporarily unavailable
//                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
//                        Task { @MainActor in
//                            self.locationManager.startUpdatingLocation()
//                        }
//                    }
//                case .denied:
//                    // Handle permission denial
//                    print("Location access denied. Please enable permissions in settings.")
//                case .network:
//                    // Retry when there's a network issue
//                    DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
//                        Task { @MainActor in
//                            self.locationManager.startUpdatingLocation()
//                        }
//                    }
//                default:
//                    print("Unhandled CLError: \(clError.code.rawValue)")
//                    showAlertMessage = "Unhandled CLError: \(clError.code.rawValue)"
//                    showAlert = true
//            }
//        } else {
//            print("Unexpected error: \(error)")
//        }
//    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Failed to get location: \(error.localizedDescription)")
        // Check the error type to decide how to handle it
        if let clError = error as? CLError {
            switch clError.code {
                case .locationUnknown:
                    // Retry after a brief delay when the location is temporarily unavailable
//                    Task {
//                        try await Task.sleep(nanoseconds: 5 * 1_000_000_000)
//                        self.locationManager.startUpdatingLocation()
//                    }
                    Task {
                        do {
                            try await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                            self.locationManager.startUpdatingLocation()
                        } catch {
                            // If the sleep is cancelled or throws, log and exit gracefully.
#if DEBUG
                            print("Retry Task cancelled or failed: \(error)")
#endif
                        }
                    }
                case .denied:
                    // Handle permission denial
                    print("Location access denied. Please enable permissions in settings.")
                case .network:
                    // Retry when there's a network issue
//                    Task {
//                        try await Task.sleep(nanoseconds: 10 * 1_000_000_000)
//                        self.locationManager.startUpdatingLocation()
//                    }
                    Task {
                          do {
                              try await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                              self.locationManager.startUpdatingLocation()
                          } catch {
                              // If the sleep is cancelled or throws, log and exit gracefully.
                              #if DEBUG
                              print("Retry Task cancelled or failed: \(error)")
                              #endif
                          }
                      }
                default:
                    print("Unhandled CLError: \(clError.code.rawValue)")
                    showAlertMessage = "Unhandled CLError: \(clError.code.rawValue)"
                    showAlert = true
            }
        } else {
            print("Unexpected error: \(error)")
        }
    }

    
    func toggleTracking() {
        isTracking.toggle()
        
        if isTracking {
            startTracking()
            startPedometer()
        } else {
            stopTracking()
        }
    }
    private func startPedometer() {
            guard CMPedometer.isStepCountingAvailable() else {
                errorMessage = "Step counting not available"
                return
            }

            let startOfDay = Calendar.current.startOfDay(for: Date())
            
            pedometer.startUpdates(
                from: startOfDay,
                withHandler: handlePedometerUpdate(data:error:)
            )
        }

    /// Core Motion calls this handler on its own background serial queue.
    nonisolated private func handlePedometerUpdate(
        data: CMPedometerData?,
        error: (any Error)?
    ) {
        let errorMessage = error?.localizedDescription
        let stepCount = data?.numberOfSteps.intValue

        Task { @MainActor [weak self] in
            guard let self else { return }

            if let errorMessage {
                self.errorMessage = errorMessage
            } else if let stepCount {
                self.stepCount = stepCount
            }
        }
    }
//    private func startTracking() {
//        // setting this will clear things on the 1st trip thru the didUpdateLocations
//        self.previousLocation = nil
//        self.locations.removeAll()
//        self.path.removeAll()
//        
//        startTime = Date() // Record the current time
//        totalTime = 0.0 // Reset total time
//        
//        locationManager.startUpdatingLocation()
//        
//        // Start pedometer updates
//        
//        if CMPedometer.isStepCountingAvailable() {
//            pedometer.startUpdates(from: Date()) { [weak self] data, error in
//                if let error = error {
//                    print("Pedometer error:      \(error.localizedDescription)")
//                    return
//                }
//                
//                DispatchQueue.main.async {
//                    self?.stepCount = data?.numberOfSteps.intValue ?? 0
//                    //                            print("stepCount: \(String(describing: self?.stepCount))")
//                }
//            }
//        }
//
//        print("Started tracking")
//    }
    @MainActor
    private func startTracking() {
        print("Started tracking Enter")
        // Setting this will clear things on the 1st trip through didUpdateLocations
        self.previousLocation = nil
        self.locations.removeAll()
        self.path.removeAll()
        
        startTime = Date() // Record the current time
        totalTime = 0.0 // Reset total time
        
        locationManager.startUpdatingLocation()
        
// FIXME: implement this code if you want to count steps... check the Task, i do not think it is required
        
        // Start pedometer updates
        // 2026-11-16 15:42 removed the pedometer counting steps since i am not counting
        /*
        if CMPedometer.isStepCountingAvailable() {
            Task { @MainActor in
                
                self.pedometer.startUpdates(from: Date()) { data, error in
                if let error = error {
//                    print("Pedometer error: \(error.localizedDescription)")
                    print("Starttracking Error")
                    return
                }
                   // self.stepCount = data!.numberOfSteps.intValue
                    // Uncomment this for debugging purposes
                    // print("stepCount: \(String(describing: self?.stepCount))")
                
            }
            }  // end Task
        }
        */

        print("Started tracking Exit")
    }
    
    private func stopTracking() {
        locationManager.stopUpdatingLocation()
//        DispatchQueue.main.async {
            self.pedometer.stopUpdates()
//        }
        trackingTimer?.invalidate()
        trackingTimer = nil
        stopTime = Date() // Record the stop time
        totalTime = stopTime.timeIntervalSince(startTime) // Calculate the total time
        
        print("Stopped tracking")
    }
    func formatDateToDate(myDate: Date)-> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        return dateFormatter.string(from: myDate)
    }
    func formatDateToTime(myDate: Date)-> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "HH:mm:ss"
        return dateFormatter.string(from: myDate)
    }
    func formatTotalTime() -> String {
        let hours = Int(totalTime) / 3600
        let minutes = (Int(totalTime) % 3600) / 60
        let seconds = Int(totalTime) % 60
        if hours > 0 {
                return String(format: "%d:%02d:%02d", hours, minutes, seconds) // Show full HH:MM:SS format
            } else if minutes > 0 {
                return String(format: "%d:%02d", minutes, seconds) // Show MM:SS format if no hours
            } else {
                return String(format: "%d", seconds) // Show only seconds if no hours or minutes
            }
    }
    func formatTotalTimeToMinutes() -> String {
        let minutes = Int(totalTime) / 60
        return String(format: "%d min", minutes)
    }
}

struct ContentView: View {
    @StateObject private var locationManager = LocationManager()
    @State private var showPath = true
    @State private var showAnnotations = true
    @StateObject private var controller = MapViewController()
    @State private var capturedImage: UIImage?
    @State private var showCapturedImageSheet = false
    var body: some View {
        ZStack {
                MapView(
                    region: $locationManager.region,
                    locations: showAnnotations ? locationManager.locations : [],
                    path: showPath ? locationManager.path : []
                )
            VStack {
                Spacer()
                // show the current date in an HStack right justified
                HStack {
                    Spacer()
                    Text("\(locationManager.formatDateToDate(myDate: Date()))")
                        .padding(.trailing, 25)
                }
                /* code to display status removed trying to debug
                HStack {
                    Text("From: \(locationManager.formatDateToTime(myDate: locationManager.startTime))")
                    Text("To: \(locationManager.formatDateToTime(myDate: locationManager.stopTime))")
                    Text("Total: \(locationManager.formatTotalTime())")
                }
                HStack {
                    Text("Home: \(locationManager.metersFromHome, specifier: "%.2f") m ")
                    Text("Steps: \(locationManager.stepCount)")
                    Text("Total: \(locationManager.totalDistance, specifier: "%.2f")")
                }
                code to display status removed trying to debug
                 */
                HStack {
                    Button(locationManager.isTracking ? "Stop Tracking" : "Track Location") {
                        locationManager.toggleTracking()
                    }
                    .alert(isPresented: $locationManager.showAlert) {
                        Alert(title: Text("Error"), message: Text("\(locationManager.showAlertMessage)"))
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(locationManager.isTracking ? Color.red : Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                    //                    .padding()
                    Button("Journal") {
                        sendtoNotes()
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                    //                    .padding()
                }
                // New buttons for toggling path and annotation visibility
                HStack {
                    Button(showPath ? "Hide Path" : "Show Path") {
                        showPath.toggle()
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(showPath ? Color.green : Color.gray)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                    //                    .padding(.horizontal)
                    
                    Button(showAnnotations ? "Hide Annotations" : "Show Annotations") {
                        showAnnotations.toggle()
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(showAnnotations ? Color.green : Color.gray)
                    .foregroundColor(.white)
                    .cornerRadius(8)
                    //                    .padding(.horizontal)
                    Button("Capture Screenshot") {
                        captureMapSnapshot()
                    }
                    .padding()
                    Button("Capture Screen") {
                        captureScreenSnapshot()
                    }
                    .padding()
                }
                .sheet(isPresented: $showCapturedImageSheet, onDismiss: {
                    // Reset capturedImage when sheet is dismissed
                    capturedImage = nil
                }) {
                    if let image = capturedImage {
                        VStack {
                            Text("Captured Image")
                                .font(.headline)
                                .padding()

                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .padding()
                            
                            Button("Dismiss") {
                                showCapturedImageSheet = false
                            }
                            .padding()
                        }
                    } else {
                        Text("No image available")
                    }
                }
            }
        }
        .onChange(of: capturedImage) { newImage in
            if newImage != nil {
                showCapturedImageSheet = true
            }
        }
    }
}
extension ContentView {
    // from chatgpt
    func captureMapSnapshot() {
        let region = locationManager.region
        // Make sure region is valid before proceeding
        guard region.span.latitudeDelta > 0, region.span.longitudeDelta > 0 else {
            print("Region not ready yet.")
            return
        }
        
        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = CGSize(width: 300, height: 300)
        
        let snapshotter = MKMapSnapshotter(options: options)
        snapshotter.start { snapshot, error in
            guard let snapshot = snapshot else {
                print("Snapshot error: \(String(describing: error))")
                return
            }
            
            let image = snapshot.image
            // Copy to clipboard
            UIPasteboard.general.image = image
            print("Snapshot image copied to clipboard.")
            DispatchQueue.main.async {
                self.capturedImage = image
                // removed: self.showCapturedImageSheet = true
            }
        }
    }
    func captureScreenSnapshot() {
        // Attempt to capture the key window or first connected scene's window
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first,
              let window = windowScene.keyWindow ?? windowScene.windows.first else {
            print("No window available to capture.")
            return
        }
        
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        let image = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        // Copy to clipboard
        UIPasteboard.general.image = image
        print("Screen image copied to clipboard.")
        
        DispatchQueue.main.async {
            self.capturedImage = image
            // removed: self.showCapturedImageSheet = true
        }
    }
    
    
//    func sendtoNotes() {
//        let note = "Walking for \(locationManager.formatTotalTimeToMinutes()) Minutes, \(String(format: "%.2f", locationManager.totalDistance)) meters, and \(locationManager.stepCount) steps"
//        
//        let shortcutName = "SwiftLogNote" // Replace with the exact name of your Shortcut
//        let formattedNote = note.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
//        
//        if let url = URL(string: "shortcuts://run-shortcut?name=\(shortcutName)&input=\(formattedNote)") {
//            if UIApplication.shared.canOpenURL(url) {
//                UIApplication.shared.open(url) { success in
//                    if success {
//                        print("Shortcut successfully called with note: \(note)")
//                    } else {
//                        print("Failed to call Shortcut.")
//                    }
//                }
//            } else {
//                print("Cannot open URL: shortcuts://run-shortcut")
//            }
//        }
//    }
    func sendtoNotes() {
        let note = "Walking for \(locationManager.formatTotalTimeToMinutes()) Minutes, \(String(format: "%.2f", locationManager.totalDistance)) meters, and \(locationManager.stepCount) steps"

        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "x-callback-url"
        components.path = "/run-shortcut"
        components.queryItems = [
            URLQueryItem(name: "name", value: "SwiftLogNote"),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: note),
            URLQueryItem(name: "x-success", value: "handibyhole://shortcut-done"),
            URLQueryItem(name: "x-cancel", value: "handibyhole://shortcut-done"),
            URLQueryItem(name: "x-error", value: "handibyhole://shortcut-done")
        ]

        guard let url = components.url else { return }
        UIApplication.shared.open(url) { success in
            print(success ? "Shortcut called" : "Failed to call Shortcut")
        }
    }
}
struct MockData {
    static let locations: [CLLocation] = [
        CLLocation(latitude: 42.98111634, longitude: -81.05080143), // Starting point
        CLLocation(latitude: 42.9825, longitude: -81.0490), // Nearby location
        CLLocation(latitude: 42.9840, longitude: -81.0480)  // Another nearby location
    ]
    
    static let path: [CLLocationCoordinate2D] = [
        CLLocationCoordinate2D(latitude: 42.98111634, longitude: -81.05080143), // Starting point
        CLLocationCoordinate2D(latitude: 42.9825, longitude: -81.0490), // First segment
        CLLocationCoordinate2D(latitude: 42.9840, longitude: -81.0480)  // Second segment
    ]
    
    static let region: MKCoordinateRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 42.98111634, longitude: -81.05080143),
        latitudinalMeters: 100,
        longitudinalMeters: 100
    )
}
class MockLocationManager: ObservableObject {
    @Published var region = MockData.region
    @Published var locations = MockData.locations
    @Published var path = MockData.path
}

#Preview {
    ContentView()
        .environmentObject(MockLocationManager())
}
