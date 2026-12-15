#if STILLGOOD_APPLE
import AppKit
import AuthenticationServices
import CryptoKit

// A session lasts until quit. Authentication issues a local namespace, never a server credential.
final class AppleSession: NSObject, ASAuthorizationControllerPresentationContextProviding, ASAuthorizationControllerDelegate {
    weak var owner: App?
    private var controller: ASAuthorizationController?
    private var challenge: String?
    private var userID: String?
    private let feedback = NSTextField(wrappingLabelWithString: "")
    private let login = ASAuthorizationAppleIDButton(authorizationButtonType: .signIn, authorizationButtonStyle: .black)
    private let guest = NSButton(title: "Continue without signing in", target: nil, action: nil)
    func present(in app:App) {
        owner = app
        let panel = NSView(frame: app.window.contentView!.bounds)
        let title = NSTextField(labelWithString:"Stillgood")
        title.font = NSFont.systemFont(ofSize:36,weight:.bold)
        let icon = NSImageView(image:NSApp.applicationIconImage)
        let copy = NSTextField(wrappingLabelWithString:"Open your local review profile. Sign in each time you open Stillgood or use a separate guest draft.")
        copy.textColor = .secondaryLabelColor
        copy.alignment = .center
        login.target=self
        login.action = #selector(start)
        login.cornerRadius=10
        guest.target=self
        guest.action = #selector(useGuest)
        guest.bezelStyle = .rounded
        feedback.alignment = .center
        feedback.textColor = .systemRed
        let stack = NSStackView(views:[icon,title,copy,login,guest,feedback])
        stack.orientation = .vertical
        stack.spacing=16
        stack.translatesAutoresizingMaskIntoConstraints=false
        panel.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo:panel.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo:panel.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant:90),icon.heightAnchor.constraint(equalToConstant:90),
            copy.widthAnchor.constraint(equalToConstant:320),feedback.widthAnchor.constraint(equalToConstant:320),
            login.widthAnchor.constraint(equalToConstant:290),login.heightAnchor.constraint(equalToConstant:46)])
        app.window.contentView=panel
        NotificationCenter.default.addObserver(self,selector:#selector(revoked),name:ASAuthorizationAppleIDProvider.credentialRevokedNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(recheck),name:NSApplication.didBecomeActiveNotification,object:nil)
    }
    @objc private func useGuest(){
        guard controller==nil else{return}
        owner?.openLibrary()
    }
    @objc private func start(){
        guard controller==nil else{return}
        let request=ASAuthorizationAppleIDProvider().createRequest()
        let state=UUID().uuidString
        challenge=state
        request.state=state
        request.requestedScopes=[]
        feedback.stringValue=""
        guest.isEnabled=false
        login.isEnabled=false
        let task=ASAuthorizationController(authorizationRequests:[request])
        task.delegate=self
        task.presentationContextProvider=self
        controller=task
        task.performRequests()
    }
    func presentationAnchor(for controller:ASAuthorizationController)->ASPresentationAnchor {
        owner!.window
    }
    private func unlock(){
        controller=nil
        challenge=nil
        login.isEnabled=true
        guest.isEnabled=true
    }
    func authorizationController(controller:ASAuthorizationController,didCompleteWithAuthorization authorization:ASAuthorization) {
        guard self.controller===controller else{return}
        guard let credential=authorization.credential as? ASAuthorizationAppleIDCredential,
              !credential.user.isEmpty,let challenge,credential.state==challenge,
              let app=owner else{unlock();feedback.stringValue="Please sign in again.";return}
        unlock()
        userID=credential.user
        let namespace=SHA256.hash(data:Data(credential.user.utf8)).map{String(format:"%02x",$0)}.joined()
        app.defaults=ReviewDefaults(db:.standard,prefix:"profile."+namespace+".")
        let menu=NSApp.mainMenu?.items.first?.submenu
        let logout=NSMenuItem(title:"Sign out and quit",action:#selector(signOut),keyEquivalent:"")
        logout.target=self
        menu?.insertItem(logout,at:0)
        app.markers=MarkerBridge(user:credential.user,app:app)
        app.openLibrary()
    }
    func authorizationController(controller:ASAuthorizationController,didCompleteWithError error:Error) {
        guard self.controller===controller else{return}
        unlock()
        if (error as? ASAuthorizationError)?.code != .canceled {feedback.stringValue="Sign-in is unavailable. Try again or continue as a guest."}
    }
    @objc private func recheck(){
        guard let userID else{return}
        ASAuthorizationAppleIDProvider().getCredentialState(forUserID:userID){[weak self] state,error in
            DispatchQueue.main.async {
                guard self?.userID == userID, error==nil, state != .authorized else{return}
                self?.signOut()
            }
        }
    }
    @objc private func revoked(){if userID != nil {signOut()}}
    @objc private func signOut(){
        userID=nil
        owner?.window.orderOut(nil)
        NSApp.terminate(nil)
    }
}
#endif

#if STILLGOOD_APPLE
import Photos

// Only send cloud identifiers to the shared store, never an action, name or local ID.
@MainActor final class MarkerBridge {
    weak var app: App?
    let sync:ReviewSync
    private var identifiers = [String:String]()
    private var generation=UUID()
    private var matches=Set<String>()
    private var pending=Set<String>()
    private var mapping:Task<Void,Never>?
    private var update:Task<Void,Never>?
    init(user:String,app:App){
        self.app=app
        sync=ReviewSync(user:user)
        sync.onChange={ [weak self] in self?.scheduleUpdate() }
    }
    private func scheduleUpdate(){
        update?.cancel()
        update=Task { @MainActor [weak self] in
            try? await Task.sleep(for:.milliseconds(400))
            if !Task.isCancelled {self?.publish()}
        }
    }
    func publish(){
        update?.cancel()
        guard let app else{return}
        let marked = sync.enabled ? identifiers.compactMap{key,token in sync.contains(token) ? key:nil} : []
        let payload:[String:Any]=["enabled":sync.enabled,"grid":sync.prefersGrid,"status":sync.status,"marked":marked]
        app.web.evaluateJavaScript("showProgressSettings("+json(payload)+")")
    }
    func handle(_ body:[String:Any]){
        guard let app, let kind=body["kind"] as? String else{return}
        switch kind{
        case "enable":
            guard let value=body["value"] as? Bool else{return}
            sync.setEnabled(value)
            map(matches)
        case "grid":
            guard sync.enabled,let value=body["value"] as? Bool else{return}
            sync.prefersGrid=value
        case "index":
            guard let keys=body["keys"] as? [String] else{return}
            map(Set(keys).intersection(app.allowed))
        case "ready": map([])
        default: return
        }
        publish()
    }
    func reset(){
        map([])
        if sync.enabled {sync.clearProgress()}
        publish()
    }
    func reviewed(_ keys:Set<String>){
        guard sync.enabled else{return}
        pending.formUnion(keys.intersection(matches))
        record()
    }
    private func record(){
        let tokens=pending.compactMap{identifiers[$0]}
        pending.subtract(identifiers.keys)
        if !tokens.isEmpty && sync.enabled {sync.record(tokens)}
    }
    private func map(_ keys:Set<String>){
        mapping?.cancel()
        matches=keys
        identifiers.removeAll()
        pending.removeAll()
        generation=UUID()
        let stamp=generation
        guard sync.enabled,let app,!keys.isEmpty else{return}
        let lookup = Dictionary(uniqueKeysWithValues:keys.compactMap{key in
            app.assets[key].map{($0.localIdentifier,key)}
        })
        mapping=Task.detached(priority:.utility){[weak self] in
            let all=Array(lookup.keys)
            var result=[String:String]()
            for start in stride(from:0,to:all.count,by:256){
                guard !Task.isCancelled else{return}
                let batch=Array(all[start..<min(start+256,all.count)])
                let values=PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers:batch)
                for (id,value) in values{
                    if let short=lookup[id], let token=try? value.get().stringValue, !token.isEmpty{result[short]=token}
                }
            }
            guard !Task.isCancelled else{return}
            await self?.complete(result,stamp:stamp)
        }
    }
    private func complete(_ result:[String:String],stamp:UUID){
        guard generation==stamp,sync.enabled else{return}
        identifiers=result
        record()
        publish()
    }
}
#endif
