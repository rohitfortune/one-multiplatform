import UIKit
import Social
import MobileCoreServices
import Photos

class ShareViewController: SLComposeServiceViewController {
    let hostAppBundleIdentifier = "com.rohitfortune.one.one"
    let sharedKey = "ShareKey"
    var sharedMedia: [SharedMediaFile] = []
    var sharedText: [String] = []
    let imageContentType = UTType.image.identifier
    let videoContentType = UTType.movie.identifier
    let textContentType = UTType.text.identifier
    let urlContentType = UTType.url.identifier
    let fileURLType = UTType.fileURL.identifier

    override func isContentValid() -> Bool {
        return true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        if let content = extensionContext!.inputItems[0] as? NSExtensionItem {
            if let contents = content.attachments {
                for (index, attachment) in (contents).enumerated() {
                    if attachment.hasItemConformingToTypeIdentifier(imageContentType) {
                        handleMediaContent(content: content, attachment: attachment, isPhoto: true, index: index)
                    } else if attachment.hasItemConformingToTypeIdentifier(textContentType) {
                        handleTextContent(content: content, attachment: attachment, index: index)
                    } else if attachment.hasItemConformingToTypeIdentifier(fileURLType) {
                        handleFileContent(content: content, attachment: attachment, index: index)
                    } else if attachment.hasItemConformingToTypeIdentifier(urlContentType) {
                        handleUrlContent(content: content, attachment: attachment, index: index)
                    } else if attachment.hasItemConformingToTypeIdentifier(videoContentType) {
                        handleMediaContent(content: content, attachment: attachment, isPhoto: false, index: index)
                    }
                }
            }
        }
    }

    override func didSelectPost() {
        print("didSelectPost");
    }

    override func configurationItems() -> [Any]! {
        return []
    }

    func handleTextContent(content: NSExtensionItem, attachment: NSItemProvider, index: Int) {
        attachment.loadItem(forTypeIdentifier: textContentType, options: nil) { [weak self] data, error in
            self?.sharedText.append(data as! String)
            if index == (content.attachments?.count ?? 0) - 1 {
                let userDefaults = UserDefaults(suiteName: "group.\(self?.hostAppBundleIdentifier ?? "")")
                userDefaults?.set(self?.sharedText, forKey: self?.sharedKey ?? "")
                userDefaults?.synchronize()
                self?.redirectToHostApp(type: .text)
            }
        }
    }

    func handleUrlContent(content: NSExtensionItem, attachment: NSItemProvider, index: Int) {
        attachment.loadItem(forTypeIdentifier: urlContentType, options: nil) { [weak self] data, error in
            if let url = data as? URL {
                self?.sharedText.append(url.absoluteString)
            }
            if index == (content.attachments?.count ?? 0) - 1 {
                let userDefaults = UserDefaults(suiteName: "group.\(self?.hostAppBundleIdentifier ?? "")")
                userDefaults?.set(self?.sharedText, forKey: self?.sharedKey ?? "")
                userDefaults?.synchronize()
                self?.redirectToHostApp(type: .text)
            }
        }
    }

    func handleMediaContent(content: NSExtensionItem, attachment: NSItemProvider, isPhoto: Bool, index: Int) {
        attachment.loadItem(forTypeIdentifier: isPhoto ? imageContentType : videoContentType, options: nil) { [weak self] data, error in
            if let url = data as? URL {
                self?.sharedMedia.append(SharedMediaFile(path: url.absoluteString, thumbnail: nil, duration: nil, type: isPhoto ? .image : .video))
            } else if let image = data as? UIImage {
                // save image to disk if necessary
            }
            if index == (content.attachments?.count ?? 0) - 1 {
                let userDefaults = UserDefaults(suiteName: "group.\(self?.hostAppBundleIdentifier ?? "")")
                userDefaults?.set(self?.toDictionary(media: self?.sharedMedia ?? []), forKey: self?.sharedKey ?? "")
                userDefaults?.synchronize()
                self?.redirectToHostApp(type: .media)
            }
        }
    }

    func handleFileContent(content: NSExtensionItem, attachment: NSItemProvider, index: Int) {
        attachment.loadItem(forTypeIdentifier: fileURLType, options: nil) { [weak self] data, error in
            if let url = data as? URL {
                self?.sharedMedia.append(SharedMediaFile(path: url.absoluteString, thumbnail: nil, duration: nil, type: .file))
            }
            if index == (content.attachments?.count ?? 0) - 1 {
                let userDefaults = UserDefaults(suiteName: "group.\(self?.hostAppBundleIdentifier ?? "")")
                userDefaults?.set(self?.toDictionary(media: self?.sharedMedia ?? []), forKey: self?.sharedKey ?? "")
                userDefaults?.synchronize()
                self?.redirectToHostApp(type: .file)
            }
        }
    }

    func redirectToHostApp(type: RedirectType) {
        let url = URL(string: "ShareMedia-\(hostAppBundleIdentifier)://dataUrl=\(sharedKey)#\(type)")
        var responder = self as UIResponder?
        let selectorOpenURL = sel_registerName("openURL:")

        while (responder != nil) {
            if (responder?.responds(to: selectorOpenURL))! {
                let _ = responder?.perform(selectorOpenURL, with: url)
            }
            responder = responder!.next
        }
        extensionContext!.completeRequest(returningItems: [], completionHandler: nil)
    }

    enum RedirectType {
        case media
        case text
        case file
    }

    func toDictionary(media: [SharedMediaFile]) -> [[String: Any]] {
        return media.map { [
            "path": $0.path,
            "thumbnail": $0.thumbnail ?? "",
            "duration": $0.duration ?? 0,
            "type": $0.type.rawValue
        ] }
    }
}

class SharedMediaFile {
    var path: String
    var thumbnail: String? // video thumbnail
    var duration: Double? // video duration in milliseconds
    var type: SharedMediaType

    init(path: String, thumbnail: String?, duration: Double?, type: SharedMediaType) {
        self.path = path
        self.thumbnail = thumbnail
        self.duration = duration
        self.type = type
    }
}

enum SharedMediaType: Int {
    case image
    case video
    case file
}
