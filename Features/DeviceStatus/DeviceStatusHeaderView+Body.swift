import AirliftFFI
import Darwin
import SwiftUI

extension DeviceStatusHeaderView {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                ZStack(alignment: .leading) {
                    if let asset = resolvedDeviceAsset,
                       let baseAsset = mappedAssetKey(for: asset),
                       let croppedImage = UIImage.smartCroppedImage(named: baseAsset) {
                        let aspect = croppedImage.size.width / max(croppedImage.size.height, 1)
                        let targetHeight: CGFloat = 110
                        let targetWidth = targetHeight * aspect

                        let screenWidth = targetWidth * 0.72
                        let screenHeight = targetHeight - 4
                        let screenOffsetX = targetWidth * 0.28
                        let notchOffsetX = screenOffsetX + (screenWidth * 0.30) - 10

                        Group {
                            if let wallpaperName = wallpaperAssetName,
                               let wallpaperImage = UIImage(named: wallpaperName) {
                                Image(uiImage: wallpaperImage)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color(.systemBackground)
                            }
                        }
                        .frame(width: screenWidth, height: screenHeight)
                        .clipShape(RoundedRectangle(cornerRadius: screenCornerRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: screenCornerRadius, style: .continuous)
                                .stroke(Color.black, lineWidth: bezelLineWidth)
                        )
                        .shadow(color: Color.black.opacity(0.4), radius: 1.5, x: 2, y: 2)
                        .offset(x: screenOffsetX, y: 0)

                        ZStack(alignment: .top) {
                            if hasDynamicIsland {
                                Capsule()
                                    .fill(Color.black)
                                    .frame(width: 17, height: 5.5)
                                    .padding(.top, 3.2)
                            } else if hasNotch {
                                BottomRoundedShape(radius: 2)
                                    .fill(Color.black)
                                    .frame(width: 18, height: 5)
                                    .padding(.top, 0)
                            }
                        }
                        .frame(width: screenWidth, height: screenHeight, alignment: .top)
                        .offset(x: notchOffsetX, y: 0)

                        Image(uiImage: croppedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(height: targetHeight)
                            .shadow(color: Color.black.opacity(0.4), radius: 1.5, x: 2, y: 2)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.secondary.opacity(0.15))
                            if isDetecting {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle())
                            } else {
                                Image(systemName: "iphone")
                                    .font(.system(size: 34, weight: .light))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(width: 65, height: 110)
                    }
                }
                .frame(width: 105, height: 120)

                VStack(alignment: .leading, spacing: 6) {
                    if isDetecting {
                        Text(L("Определение айфона..."))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(.secondary)
                    } else {
                        Text(currentDisplayName())
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }

                    Text(iosVersionString)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundColor(.secondary)

                    if !isDetecting && resolvedDeviceAsset == nil {
                        Text(L("Цвет не определён"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(exploitTitleText)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))

                        Text(exploitVersionText)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                    }
                    .foregroundColor(exploitBadgeColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(exploitBadgeColor.opacity(0.15))
                    )
                }

                Spacer()
            }

            Divider()
                .padding(.vertical, 2)

            Button {
                showDevicePickerSheet = true
            } label: {
                HStack {
                    Text(L("Сменить цвет и модель"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(FluidPressButtonStyle())

            Divider()
                .padding(.vertical, 2)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showLanguagePickerSheet = true
            } label: {
                HStack {
                    Text(L("Сменить язык"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(FluidPressButtonStyle())
        }
        .padding(.vertical, 10)
        .listRowBackground(cardBackgroundShape)
        .hideRowSeparatorCompat()
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .onAppear {
            loadSavedOrDetectDevice()
        }
        .onChange(of: savedDeviceIndex) { _ in
            if isManualDeviceOverride, savedDeviceIndex >= 0 && savedDeviceIndex < catalog.count {
                resolvedDeviceAsset = catalog[savedDeviceIndex].asset
            }
        }
        .onChange(of: debugDeviceIdentifier) { newVal in
            if isManualDeviceOverride, !newVal.isEmpty {
                resolvedDeviceAsset = newVal
            }
        }
        .onChange(of: selectedExploitRaw) { _ in
            if !isManualDeviceOverride {
                refreshDeviceDetection(force: true)
            }
        }
        .sheet(isPresented: $showDevicePickerSheet) {
            ManualDevicePickerSheet(
                savedDeviceIndex: $savedDeviceIndex,
                debugDeviceIdentifier: $debugDeviceIdentifier,
                isManualDeviceOverride: $isManualDeviceOverride,
                currentDetectedIndex: detectedCatalogIndex,
                catalog: catalog,
                onResetToAuto: {
                    refreshDeviceDetection(force: true)
                }
            )
            .sheetDetentsMediumLarge()
        }
        .sheet(isPresented: $showLanguagePickerSheet) {
            AppLanguagePickerView(selectedLanguage: $selectedLanguage)
        }
    }
}
