// MARK: - SettingsSupport.swift
// Swiss Knife — объединено из: AppInfoCell.swift, LinkCreditCell.swift, LicenseView.swift, GetLicenseDict.swift

import Foundation
import SwiftUI

// MARK: - AppInfoCell

public struct AppInfoCell: View {
    public init() {}
    
    public var body: some View {
        HStack(spacing: 14) {
            AppIcon()
            VStack(alignment: .leading) {
                Text(AppInfo.appName)
                    .font(Font.title3.weight(.semibold))
                Text("Version \(AppInfo.appVersion) (\(AppInfo.appBuild))")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// icon for AppInfoCell
public struct AppIcon: View {
    var image: Image
    
    init(image: Image = Image(uiImage: AppInfo.appIcon ?? UIImage())) {
        self.image = image
    }
    
    public var body: some View {
        if #available(iOS 26.0, *) {
            image
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18))
        } else {
            image
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.primary.opacity(0.2), lineWidth: 2)
                }
        }
    }
}

// MARK: - LinkCreditCell

public struct LinkCreditCell<Icon: View>: View {
    var image: Icon
    var name: String
    var description: String
    var url: String
    @Environment(\.openURL) var openURL
    
    public init(name: String, description: String, url: String = "", @ViewBuilder image: () -> Icon) {
        self.image = image()
        self.name = name
        self.description = description
        self.url = url
    }
    
    public var body: some View {
        Button(action: {
            if !url.isEmpty, let link = URL(string: url) { openURL(link) }
        }) {
            HStack(spacing: spacing.creditCell) {
                image
                VStack(alignment: .leading) {
                    Text(L(name))
                        .fontWeight(.semibold)
                    Text(L(description))
                        .multilineTextAlignment(.leading)
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !url.isEmpty {
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .imageScale(.small)
                }
            }
        }
        .foregroundStyle(Color(.label))
    }
}

// icon for credits cell
public struct LinkCreditIcon: View {
    var url: String
    
    init(url: String) {
        self.url = url
    }
    
    public var body: some View {
        if #available(iOS 26.0, *) {
            CompatAsyncImage(url: URL(string: url)) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: 40, height: 40)
                    .background(Color(.systemGray6))
                    .clipShape(Circle())
                    .glassEffect(.regular, in: Circle())
            } placeholder: {
                ProgressView()
                    .frame(width: 40, height: 40)
            }
        } else {
            CompatAsyncImage(url: URL(string: url)) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: 40, height: 40)
                    .background(Color(.systemGray6))
                    .clipShape(Circle())
                    .overlay {
                        Circle()
                            .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                    }
            } placeholder: {
                ProgressView()
                    .frame(width: 40, height: 40)
            }
        }
    }
}

// MARK: - LicenseView

public struct LicenseView: View {
    @State var licenseDict: [String : String] = [:]
    public init() {}
    
    public var body: some View {
        NavigationView {
            List {
                ForEach(licenseDict.keys.sorted(), id: \.self) { name in
                    if let text = licenseDict[name] {
                        let splitName = name.split(separator: "_")
                        let license = splitName.first ?? ""
                        let creditor = splitName.last ?? ""
                        NavigationLink(creditor, destination: LicenseDetailsView(name: "\(license) License | \(creditor)", licenseText: text))
                    }
                }
            }
            .navigationTitle("Licenses")
        }
        .navigationViewStyle(.stack)
        .onAppear {
            licenseDict = getLicenseDict()
        }
    }
}

public struct LicenseDetailsView: View {
    var name: String
    var licenseText: String
    
    public init(name: String, licenseText: String) {
        self.name = name
        self.licenseText = licenseText
    }
    
    public var body: some View {
        List {
            Section(header: HeaderLabel(text: name, icon: "person.text.rectangle")) {
                Text(licenseText)
                    .font(.system(.subheadline, design: .monospaced))
                    .contextMenu {
                        Button(action: {
                            UIPasteboard.general.string = licenseText
                        }) {
                            Label("Copy to Clipboard", systemImage: "doc.on.doc")
                        }
                    }
            }
        }
    }
}

// MARK: - GetLicenseDict

public func getLicenseDict() -> [String : String] {
    var licenseDict: [String : String] = [:]
    let bundleURL = Bundle.main.bundleURL
    
    if let licensesURL = try? FileManager.default.contentsOfDirectory(at: bundleURL, includingPropertiesForKeys: nil) {
        for url in licensesURL {
            // block it if it's not an actual license
            let fileName = url.deletingPathExtension().lastPathComponent
            let fileExtension = url.pathExtension
            
            if fileName.contains("_") && fileExtension == "txt" {
                let licenseText = try? String(contentsOf: url)
                licenseDict[fileName] = licenseText
            }
        }
    }
    return licenseDict
}
