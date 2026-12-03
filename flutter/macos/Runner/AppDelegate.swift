import Cocoa
import FlutterMacOS
import Sparkle

@main
class AppDelegate: FlutterAppDelegate {
    var launched = false;
    /// Mises à jour par Sparkle (License Vault) : démarré seulement dans la fenêtre principale d'AF-Remote.
    let misesAJour = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    private var misesAJourDemarrees = false

    private func demarrerMisesAJour() {
        guard !misesAJourDemarrees else { return }
        misesAJourDemarrees = true
        misesAJour.startUpdater()
        misesAJour.updater.automaticallyChecksForUpdates = true
    }
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
      dummy_method_to_enforce_bundling()
    // https://github.com/leanflutter/window_manager/issues/214
    return false
  }
    
    override func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        if (launched) {
            handle_applicationShouldOpenUntitledFile();
        }
        return true
    }
    
    override func applicationDidFinishLaunching(_ aNotification: Notification) {
        launched = true;
        NSApplication.shared.activate(ignoringOtherApps: true);
        // AF-Remote se relance lui-même avec des arguments (service, gestionnaire de connexions, session…) :
        // seul le lancement simple, celui de l'utilisateur, cherche les mises à jour.
        if CommandLine.arguments.dropFirst().allSatisfy({ !$0.hasPrefix("--") }) {
            demarrerMisesAJour()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.misesAJour.updater.checkForUpdatesInBackground()
            }
        }
    }

    /// Menu « AF-Remote » → « Rechercher des mises à jour… ».
    @IBAction func rechercherMisesAJour(_ sender: Any?) {
        demarrerMisesAJour()
        misesAJour.checkForUpdates(sender)
    }
}
