import SwiftUI
import CoreLocation
import WebKit

final class LocationGateManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var status: CLAuthorizationStatus
    @Published var currentCoord: CLLocationCoordinate2D?

    override init() {
        self.status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.status = manager.authorizationStatus
            if self.status == .authorizedWhenInUse || self.status == .authorizedAlways {
                self.manager.startUpdatingLocation()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let loc = locations.last {
            DispatchQueue.main.async {
                self.currentCoord = loc.coordinate
            }
        }
    }

    var isUnlocked: Bool {
        status == .authorizedWhenInUse || status == .authorizedAlways
    }
}

struct GhostlyMapWebView: UIViewRepresentable {
    let initialCoord: CLLocationCoordinate2D?

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptEnabled = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0, green: 0, blue: 0, alpha: 1)
        webView.scrollView.backgroundColor = UIColor(red: 0, green: 0, blue: 0, alpha: 1)
        webView.uiDelegate = context.coordinator
        webView.loadHTMLString(Self.mapHTML(initialCoord: initialCoord), baseURL: nil)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKUIDelegate {
        @available(iOS 15.0, *)
        func webView(_ webView: WKWebView,
                     requestGeolocationPermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(.grant)
        }
    }

    static func mapHTML(initialCoord: CLLocationCoordinate2D?) -> String {
        let lat = initialCoord?.latitude ?? 51.5136
        let lon = initialCoord?.longitude ?? 7.4653
        let latStr = String(format: "%.5f", lat)
        let lonStr = String(format: "%.5f", lon)

        return """
        <!DOCTYPE html>
        <html>
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
          <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css"/>
          <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
          <style>
            * { box-sizing: border-box; }
            html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; background: #000000; color: #fff; font-family: -apple-system, sans-serif; }
            .hud-top { position: fixed; top: 52px; left: 12px; right: 12px; z-index: 999; display: flex; flex-direction: column; gap: 8px; }
            .row { display: flex; gap: 6px; }
            input { flex: 1; padding: 10px 12px; border-radius: 10px; border: 1px solid #FF1E38; background: rgba(0,0,0,0.88); color: #fff; font-size: 14px; }
            button { padding: 10px 12px; border-radius: 10px; border: 1px solid #FF1E38; background: #000000; color: #fff; font-weight: 600; font-size: 13px; }
            button.active, button.primary { background: #FF1E38; color: #000000; }
            .hud-bottom { position: fixed; bottom: 24px; left: 12px; right: 12px; z-index: 999; background: rgba(0,0,0,0.92); border: 1px solid #FF1E38; border-radius: 14px; padding: 12px; }
            .meta { display: flex; justify-content: space-between; font-size: 13px; margin-bottom: 10px; color: #ffb3bc; }
          </style>
        </head>
        <body>
          <div class="hud-top">
            <div class="row">
              <input id="query" placeholder="Search city/place or lat, lon" />
              <button class="primary" onclick="searchPlace()">Go</button>
            </div>
            <div class="row">
              <button id="btn-street" class="active" onclick="setLayer('street')">Street Map</button>
              <button id="btn-dark" onclick="setLayer('dark')">Dark Map</button>
              <button id="btn-sat" onclick="setLayer('satellite')">Satellite</button>
            </div>
          </div>
          <div id="map"></div>
          <div class="hud-bottom">
            <div class="meta">
              <span id="coords">Pin: \(latStr), \(lonStr)</span>
              <span id="timer">00:00</span>
            </div>
            <div class="row">
              <button class="primary" style="flex:1" onclick="startMove()">Move here</button>
              <button style="flex:1" onclick="stopMove()">Stop</button>
            </div>
          </div>
          <script>
            let curLat = \(latStr), curLon = \(lonStr);
            let targetLat = curLat, targetLon = curLon;
            let moving = false, seconds = 0, timerId = null, moveId = null;

            const layers = {
              street: L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 19 }),
              dark: L.tileLayer('https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png', { maxZoom: 19 }),
              satellite: L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', { maxZoom: 19 })
            };

            const map = L.map('map', { center: [curLat, curLon], zoom: 13, layers: [layers.street], zoomControl: false });
            let pin = L.circleMarker([targetLat, targetLon], { radius: 9, color: '#FF1E38', fillColor: '#FF1E38', fillOpacity: 0.9 }).addTo(map);

            function updateCoordLabel() {
              document.getElementById('coords').innerText = `Pin: ${targetLat.toFixed(5)}, ${targetLon.toFixed(5)}`;
            }

            map.on('click', (e) => {
              targetLat = e.latlng.lat;
              targetLon = e.latlng.lng;
              pin.setLatLng([targetLat, targetLon]);
              updateCoordLabel();
            });

            function setLayer(name) {
              Object.values(layers).forEach(l => map.removeLayer(l));
              layers[name].addTo(map);
              ['street','dark','satellite'].forEach(k => document.getElementById('btn-' + k).classList.remove('active'));
              document.getElementById('btn-' + (name === 'satellite' ? 'sat' : name)).classList.add('active');
            }

            async function searchPlace() {
              const raw = document.getElementById('query').value.trim();
              if (!raw) return;
              const parts = raw.split(',');
              if (parts.length === 2 && !isNaN(parseFloat(parts[0])) && !isNaN(parseFloat(parts[1]))) {
                targetLat = parseFloat(parts[0]);
                targetLon = parseFloat(parts[1]);
                pin.setLatLng([targetLat, targetLon]);
                map.setView([targetLat, targetLon], 14);
                updateCoordLabel();
                return;
              }
              const res = await fetch(`https://nominatim.openstreetmap.org/search?format=json&limit=1&q=${encodeURIComponent(raw)}`);
              const data = await res.json();
              if (data && data[0]) {
                targetLat = parseFloat(data[0].lat);
                targetLon = parseFloat(data[0].lon);
                pin.setLatLng([targetLat, targetLon]);
                map.setView([targetLat, targetLon], 14);
                updateCoordLabel();
              }
            }

            function formatMMSS(sec) {
              const m = String(Math.floor(sec / 60)).padStart(2, '0');
              const s = String(sec % 60).padStart(2, '0');
              return `${m}:${s}`;
            }

            function startMove() {
              if (moving) return;
              moving = true;
              seconds = 0;
              document.getElementById('timer').innerText = formatMMSS(seconds);
              timerId = setInterval(() => {
                seconds += 1;
                document.getElementById('timer').innerText = formatMMSS(seconds);
              }, 1000);
              moveId = setInterval(() => {
                curLat += (targetLat - curLat) * 0.15;
                curLon += (targetLon - curLon) * 0.15;
                map.panTo([curLat, curLon], { animate: false });
              }, 200);
            }

            function stopMove() {
              moving = false;
              clearInterval(timerId);
              clearInterval(moveId);
            }
          </script>
        </body>
        </html>
        """
    }
}

struct ContentView: View {
    @StateObject private var locGate = LocationGateManager()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if locGate.isUnlocked {
                GhostlyMapWebView(initialCoord: locGate.currentCoord)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 16) {
                    Text("GHOSTLY")
                        .font(.system(size: 28, weight: .black))
                        .foregroundColor(Color(red: 1.0, green: 30/255, blue: 56/255))
                    Text("Location permission is required to unlock map pin placement, search, and movement controls.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.white)
                        .padding(.horizontal, 28)
                    Button("Allow Location Access") {
                        locGate.requestPermission()
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .background(Color(red: 1.0, green: 30/255, blue: 56/255))
                    .foregroundColor(.black)
                    .font(.headline)
                    .cornerRadius(10)
                }
            }
        }
    }
}
