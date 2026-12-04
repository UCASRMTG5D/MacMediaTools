import AppKit
import AVFoundation
import SwiftUI

// MARK: - Quick Mode Group

struct DuplicateVideoGroup: Identifiable {
	let id: String
	let keyDescription: String
	let files: [URL]
}

// MARK: - Main View

struct DuplicateVideoView: View {

	/// The model is owned by RootView so a running scan survives view switches.
	@ObservedObject var scanModel: DuplicateVideoScanModel

	// --- UI-only state (resets when view is deinited) ---
	@State private var ignoredQuickSet: Set<String> = []
	@State private var ignoredDeepSet: Set<String> = []
	@State private var expandedComparisonClusterID: String? = nil
	/// 记录「被手动收起缩略图对比」的分组 ID。默认展开，点标题才收起。
	@State private var collapsedQuickGroups: Set<String> = []
	@State private var collapsedDeepClusters: Set<String> = []
	/// 冲突裁决弹窗状态：非 nil 时弹出 WorkConflictDialog
	@State private var conflictResult: WorkManager.WorkStartResult? = nil
	@State private var pendingWriteDir: URL? = nil

	// MARK: - Computed

	private var displayedQuickGroups: [DuplicateVideoGroup] {
		scanModel.quickGroups.filter { !ignoredQuickSet.contains($0.id) }
	}

	private var displayedDeepClusters: [SimilarVideoClusterer.Cluster] {
		scanModel.deepClusters.filter { !ignoredDeepSet.contains($0.id) }
	}

	// MARK: - Body

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 14) {
				modePicker
				folderRow
				statusTextRow
				actionRow
				if scanModel.detectionMode == .deep { deepConfigSection }
				if let errorMessage = scanModel.errorMessage { errorRow(msg: errorMessage) }
				Divider()
				resultsSection
			}
			.padding()
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.scrollIndicators(.visible)
		.background(Color(NSColor.controlBackgroundColor))
		.sheet(item: $conflictResult) { result in
			conflictSheet(result, writeDir: pendingWriteDir)
		}
	}

	// MARK: - Subviews

	private var modePicker: some View {
		Picker("检测模式", selection: $scanModel.detectionMode) {
			ForEach(VideoDetectionMode.allCases, id: \.self) { mode in
				Text(mode.rawValue).tag(mode)
			}
		}
		.pickerStyle(.segmented)
		.frame(width: 280)
		.disabled(scanModel.isWorking)
		.onChange(of: scanModel.detectionMode) { _ in
			scanModel.clearResults()
			ignoredQuickSet = []
			ignoredDeepSet = []
			collapsedQuickGroups = []
			collapsedDeepClusters = []
			expandedComparisonClusterID = nil
		}
	}

	private var folderRow: some View {
		HStack {
			OpenPanelButton(title: "选择文件夹…", mode: .folder) { urls in
				scanModel.folderURL = urls.first
				scanModel.clearResults()
				ignoredQuickSet = []
				ignoredDeepSet = []
				collapsedQuickGroups = []
				collapsedDeepClusters = []
				expandedComparisonClusterID = nil
			}
			.disabled(scanModel.isWorking)
			Text(scanModel.folderURL?.path ?? "未选择")
				.lineLimit(1)
				.truncationMode(.middle)
		}
	}

	private var statusTextRow: some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(scanModel.statusText)
				.foregroundStyle(.secondary)
			if scanModel.detectionMode == .deep && scanModel.isWorking && !scanModel.deepPhase.isEmpty {
				Text(scanModel.deepPhase)
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
	}

	private var actionRow: some View {
		HStack(spacing: 12) {
			Button(scanModel.isWorking ? "扫描中…" : "开始扫描") {
				startScanWithArbitration()
			}
			.disabled(scanModel.isWorking || scanModel.folderURL == nil)

			if scanModel.isWorking {
				ProgressView()
				if scanModel.detectionMode == .quick {
					Text("\(scanModel.processedCount)/\(scanModel.totalCount)")
						.monospacedDigit()
						.foregroundStyle(.secondary)
				}
			}
		}
	}

	// MARK: - 冲突仲裁启动

	/// 开始扫描前先经 WorkManager 仲裁：无运行中任务直接启动；
	/// 有他者运行时按同文件夹改写冲突情况弹窗询问（替换/排队/并行）。
	private func startScanWithArbitration() {
		// 快速模式只读不落盘 → writeDir=nil（不参与冲突）；精细模式写 hash_cache 目录
		let writeDir: URL? = scanModel.detectionMode == .quick ? nil : scanModel.effectiveCacheDir
		let result = WorkManager.shared.requestStart(.duplicateVideos, writeDir: writeDir)
		switch result {
		case .allowed:
			WorkManager.shared.registerStarted(.duplicateVideos, writeDir: writeDir)
			scanModel.startScan()
		case .conflict, .choice:
			pendingWriteDir = writeDir
			conflictResult = result
		case .denied:
			break
		}
	}

	/// 冲突弹窗内容：根据裁决结果渲染三选项，冲突时「并行」灰色 + hover 原因
	private func conflictSheet(_ result: WorkManager.WorkStartResult, writeDir: URL?) -> some View {
		let runningName: String
		let runningFeature: ToolFeature?
		switch result {
		case .conflict(let running, _), .choice(let running, _, _):
			runningName = running.rawValue
			runningFeature = running
		default:
			runningName = ""
			runningFeature = nil
		}
		return WorkConflictDialog(
			result: result,
			runningName: runningName,
			onReplace: {
				if let running = runningFeature {
					WorkManager.shared.replaceRunning(running)
				}
				conflictResult = nil
				pendingWriteDir = nil
				WorkManager.shared.registerStarted(.duplicateVideos, writeDir: writeDir)
				scanModel.startScan()
			},
			onQueue: {
				conflictResult = nil
				pendingWriteDir = nil
				// 返回：不启动新任务，保留运行中任务继续
			},
			onParallel: {
				conflictResult = nil
				pendingWriteDir = nil
				WorkManager.shared.registerStarted(.duplicateVideos, writeDir: writeDir)
				scanModel.startScan()
			}
		)
	}

	@ViewBuilder
	private var deepConfigSection: some View {
		GroupBox {
			VStack(alignment: .leading, spacing: 10) {
				// Cache directory
				HStack {
					Text("缓存目录")
					OpenPanelButton(title: "选择目录…", mode: .folder) { urls in
						scanModel.cacheDirectory = urls.first
					}
					.buttonStyle(.borderless)
					if scanModel.cacheDirectory == nil {
						Text("（默认：视频目录下）")
							.foregroundStyle(.secondary)
							.font(.caption)
					} else {
						Text(scanModel.cacheDirectory?.path ?? "")
							.lineLimit(1)
							.truncationMode(.middle)
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}

				// Subfolder toggle
				Toggle("在缓存目录中新建文件夹存放", isOn: $scanModel.createSubfolder)
					.disabled(scanModel.isWorking)

				Text("哈希缓存可大幅加速后续重复检测，仅存储视频的数字指纹（每部约 700 字节），占用空间极小。")
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)

				Divider()

				// Debug mode
				Toggle("调试模式（仅检测部分视频，不修改缓存）", isOn: $scanModel.debugMode)
					.disabled(scanModel.isWorking)

				if scanModel.debugMode {
					HStack {
						Text("采样比例: \(Int(scanModel.sampleFraction * 100))%")
							.font(.caption)
						Slider(value: $scanModel.sampleFraction, in: 0.1...1.0, step: 0.1)
					}
					.padding(.leading, 20)
				}
			}
			.padding(8)
		} label: {
			Label("精细检测设置", systemImage: "gearshape")
				.font(.headline)
		}
	}

	private func errorRow(msg: String) -> some View {
		Text(msg)
			.foregroundStyle(.red)
	}

	@ViewBuilder
	private var resultsSection: some View {
		switch scanModel.detectionMode {
		case .quick:
			quickResultsView
		case .deep:
			deepResultsView
		}
	}

	// MARK: - Quick Results

	@ViewBuilder
	private var quickResultsView: some View {
		VStack(alignment: .leading, spacing: 6) {
			let groups = displayedQuickGroups
			Text("重复组数：\(groups.count)\(ignoredQuickSet.isEmpty ? "" : "（已忽略 \(ignoredQuickSet.count) 组）")")
				.foregroundStyle(.secondary)

			if !groups.isEmpty {
				LazyVStack(alignment: .leading, spacing: 10) {
					ForEach(groups) { group in
						quickGroupRow(group)
					}
				}
			}
		}
	}

	private func quickGroupRow(_ group: DuplicateVideoGroup) -> some View {
		let isCollapsed = collapsedQuickGroups.contains(group.id)
		return VStack(alignment: .leading, spacing: 8) {
			// 标题行：点击切换缩略图对比的显示 / 收起（默认显示）
			Button {
				withAnimation(.easeInOut(duration: 0.18)) {
					if isCollapsed {
						collapsedQuickGroups.remove(group.id)
					} else {
						collapsedQuickGroups.insert(group.id)
					}
				}
			} label: {
				HStack(spacing: 6) {
					Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
						.font(.caption.weight(.semibold))
						.foregroundStyle(.secondary)
						.frame(width: 12)
					Text("重复 \(group.files.count) 个（\(group.keyDescription)）")
						.font(.system(.body, design: .monospaced))
					Spacer(minLength: 8)
					Text(isCollapsed ? "显示对比" : "收起对比")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.help(isCollapsed ? "点击显示缩略图对比" : "点击收起缩略图对比")

			if !isCollapsed {
				// 首帧缩略图对比：默认展示
				ScrollView(.horizontal, showsIndicators: true) {
					LazyHStack(spacing: 8) {
						ForEach(group.files, id: \.self) { url in
							VideoPosterThumbnail(url: url, size: 140)
						}
					}
					.padding(.vertical, 4)
				}

				ForEach(group.files, id: \.self) { url in
					HStack(spacing: 10) {
						Text(url.path)
							.font(.system(size: 12))
							.lineLimit(2)
							.truncationMode(.middle)
							.layoutPriority(1)
						Spacer(minLength: 8)
						Button("在 Finder 中显示") {
							NSWorkspace.shared.activateFileViewerSelecting([url])
						}
						.buttonStyle(.bordered)
						.controlSize(.regular)
						Button("删除") {
							deleteQuickFile(url)
						}
						.buttonStyle(.bordered)
						.tint(.red)
						.controlSize(.regular)
					}
				}
				Divider()
				HStack {
					Button("本次忽略") {
						ignoreQuickGroup(group)
					}
					.buttonStyle(.bordered)
					.tint(.orange)
					.controlSize(.regular)
					Spacer()
				}
			}
		}
		.padding(10)
		.background(.quaternary.opacity(0.6))
		.clipShape(RoundedRectangle(cornerRadius: 8))
	}

	// MARK: - Deep Results

	@ViewBuilder
	private var deepResultsView: some View {
		VStack(alignment: .leading, spacing: 6) {
			let clusters = displayedDeepClusters
			Text("相似组数：\(clusters.count)\(ignoredDeepSet.isEmpty ? "" : "（已忽略 \(ignoredDeepSet.count) 组）")")
				.foregroundStyle(.secondary)
			if scanModel.debugMode {
				Text("（调试模式：仅检测部分视频，缓存不会被修改）")
					.font(.caption)
					.foregroundStyle(.orange)
			}

			if !clusters.isEmpty {
				LazyVStack(alignment: .leading, spacing: 10) {
					ForEach(clusters) { cluster in
						deepClusterRow(cluster)
					}
				}
			}
		}
	}

	private func deepClusterRow(_ cluster: SimilarVideoClusterer.Cluster) -> some View {
		let similarityText = "相似 \(cluster.items.count) 个（平均相似度 \(Int(cluster.meanSimilarity * 100))%）"
		let isComparing = expandedComparisonClusterID == cluster.id
		let isCollapsed = collapsedDeepClusters.contains(cluster.id)
		return VStack(alignment: .leading, spacing: 8) {
			// 标题行：点击切换缩略图对比的显示 / 收起（默认显示）
			Button {
				withAnimation(.easeInOut(duration: 0.18)) {
					if isCollapsed {
						collapsedDeepClusters.remove(cluster.id)
					} else {
						collapsedDeepClusters.insert(cluster.id)
					}
				}
			} label: {
				HStack(spacing: 6) {
					Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
						.font(.caption.weight(.semibold))
						.foregroundStyle(.secondary)
						.frame(width: 12)
					Text(similarityText)
						.font(.system(.body, design: .monospaced))
					Spacer(minLength: 8)
					Text(isCollapsed ? "显示对比" : "收起对比")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.help(isCollapsed ? "点击显示缩略图对比" : "点击收起缩略图对比")

			if !isCollapsed {
				// 首帧缩略图对比：默认展示（轻量，不创建播放器）
				ScrollView(.horizontal, showsIndicators: true) {
					LazyHStack(spacing: 8) {
						ForEach(cluster.items) { item in
							VideoPosterThumbnail(url: item.url, size: 160)
						}
					}
					.padding(.vertical, 4)
				}

				// 需要同步播放时再展开完整播放器面板（按需创建 AVPlayer）
				Button {
					withAnimation(.easeInOut(duration: 0.2)) {
						if isComparing {
							expandedComparisonClusterID = nil
						} else {
							expandedComparisonClusterID = cluster.id
						}
					}
				} label: {
					HStack(spacing: 6) {
						Image(systemName: isComparing ? "chevron.up" : "play.rectangle.on.rectangle")
						Text(isComparing ? "收起播放器对比" : "展开播放器对比（同步播放）")
							.font(.subheadline)
					}
				}
				.buttonStyle(.bordered)
				.controlSize(.regular)

				if isComparing {
					VideoComparisonPanel(items: cluster.items)
						.frame(minHeight: 220)
						.transition(.opacity.combined(with: .scale(scale: 0.96)))
				}

				Divider().padding(.vertical, 4)

				ForEach(cluster.items) { item in
					HStack(spacing: 10) {
						VStack(alignment: .leading, spacing: 2) {
							Text(item.url.path)
								.font(.system(size: 12))
								.lineLimit(2)
								.truncationMode(.middle)
							let meta = metaString(for: item)
							Text(meta)
								.font(.caption)
								.foregroundStyle(.secondary)
						}
						.layoutPriority(1)
						Spacer(minLength: 8)
						Button("在 Finder 中显示") {
							NSWorkspace.shared.activateFileViewerSelecting([item.url])
						}
						.buttonStyle(.bordered)
						.controlSize(.regular)
						Button("移到废纸篓") {
							deleteDeepItem(item, from: cluster)
						}
						.buttonStyle(.bordered)
						.tint(.red)
						.controlSize(.regular)
					}
				}
				Divider()
				HStack {
					Button("本次忽略") {
						ignoreDeepCluster(cluster)
					}
					.buttonStyle(.bordered)
					.tint(.orange)
					.controlSize(.regular)
					Spacer()
				}
			}
		}
		.padding(10)
		.background(.quaternary.opacity(0.6))
		.clipShape(RoundedRectangle(cornerRadius: 8))
	}

	private func fileSizeString(_ bytes: UInt64) -> String {
		let b = Double(bytes)
		if b < 1024 {
			return "\(bytes) B"
		} else if b < 1024 * 1024 {
			return String(format: "%.1f KB", b / 1024)
		} else if b < 1024 * 1024 * 1024 {
			return String(format: "%.1f MB", b / (1024 * 1024))
		} else {
			return String(format: "%.2f GB", b / (1024 * 1024 * 1024))
		}
	}

	private func metaString(for item: SimilarVideoClusterer.ClusterItem) -> String {
		let w = Int(item.resolution.width.rounded())
		let h = Int(item.resolution.height.rounded())
		let resolutionStr = "\(w)×\(h)"

		let bitrateStr: String
		if item.bitrate > 1_000_000 {
			bitrateStr = String(format: "%.1f Mbps", item.bitrate / 1_000_000)
		} else if item.bitrate > 1_000 {
			bitrateStr = String(format: "%.0f Kbps", item.bitrate / 1_000)
		} else {
			bitrateStr = "N/A"
		}

		let fpsStr = item.frameRate > 1 ? String(format: "%.2f fps", item.frameRate) : "N/A"

		let df = DateFormatter()
		df.dateFormat = "yyyy-MM-dd"
		let createStr = item.creationDate > 0 ? df.string(from: Date(timeIntervalSince1970: item.creationDate)) : "N/A"
		let modStr = item.modificationDate > 0 ? df.string(from: Date(timeIntervalSince1970: item.modificationDate)) : "N/A"

		return "相似度 \(Int(item.similarityToCentroid * 100))%  ·  大小 \(fileSizeString(item.fileSize))  ·  \(formatTime(item.durationSeconds))  ·  \(resolutionStr)  ·  \(bitrateStr)  ·  \(fpsStr)  ·  创建 \(createStr)  ·  修改 \(modStr)"
	}

	// MARK: - Ignore (Quick)

	private func ignoreQuickGroup(_ group: DuplicateVideoGroup) {
		let alert = NSAlert()
		alert.messageText = "本次忽略"
		alert.informativeText = """
			确定要忽略这组重复视频吗？

			这组视频将从当前结果中隐藏，但下次检测时仍会被检出。
			"""
		alert.alertStyle = .informational
		alert.addButton(withTitle: "确定")
		alert.addButton(withTitle: "取消")

		if alert.runModal() == .alertFirstButtonReturn {
			ignoredQuickSet.insert(group.id)
		}
	}

	// MARK: - Ignore (Deep)

	private func ignoreDeepCluster(_ cluster: SimilarVideoClusterer.Cluster) {
		let alert = NSAlert()
		alert.messageText = "本次忽略"
		alert.informativeText = """
			确定要忽略这组相似视频吗？

			这组视频将从当前结果中隐藏，但下次检测时仍会被检出。
			"""
		alert.alertStyle = .informational
		alert.addButton(withTitle: "确定")
		alert.addButton(withTitle: "取消")

		if alert.runModal() == .alertFirstButtonReturn {
			ignoredDeepSet.insert(cluster.id)
		}
	}

	// MARK: - Delete (Quick)

	private func deleteQuickFile(_ url: URL) {
		guard confirmAndTrash(url: url) else { return }
		scanModel.quickGroups = scanModel.quickGroups.compactMap { group in
			let remaining = group.files.filter { $0 != url }
			guard remaining.count > 1 else { return nil }
			return DuplicateVideoGroup(id: group.id, keyDescription: group.keyDescription, files: remaining)
		}
	}

	// MARK: - Delete (Deep)

	private func deleteDeepItem(_ item: SimilarVideoClusterer.ClusterItem, from cluster: SimilarVideoClusterer.Cluster) {
		guard confirmAndTrash(url: item.url) else { return }
		let clusterId = cluster.id
		scanModel.deepClusters = scanModel.deepClusters.compactMap { c in
			guard c.id == clusterId else { return c }
			let remaining = c.items.filter { $0.url != item.url }
			guard remaining.count >= 2 else { return nil }
			let meanSim = remaining.reduce(0.0) { $0 + $1.similarityToCentroid } / Double(remaining.count)
			return SimilarVideoClusterer.Cluster(id: c.id, items: remaining, meanSimilarity: meanSim)
		}
	}
}

// MARK: - ClusterItem Identifiable conformance

extension SimilarVideoClusterer.ClusterItem: Identifiable {
	var id: String { url.path }
}

// MARK: - 视频首帧缩略图

/// 轻量视频首帧缩略图：只解码第一帧，不创建播放器。
/// 用于结果行默认展示的缩略图对比（需要同步播放时再展开 VideoComparisonPanel）。
private struct VideoPosterThumbnail: View {
	let url: URL
	let size: CGFloat
	@State private var image: NSImage? = nil
	@State private var isLoading = true

	var body: some View {
		VStack(spacing: 4) {
			ZStack {
				if let image {
					Image(nsImage: image)
						.resizable()
						.aspectRatio(contentMode: .fill)
				} else {
					RoundedRectangle(cornerRadius: 6)
						.fill(Color.secondary.opacity(0.1))
						.overlay(
							VStack(spacing: 4) {
								Image(systemName: "film")
									.font(.system(size: size * 0.22))
									.foregroundStyle(.secondary)
								if isLoading {
									ProgressView().scaleEffect(0.5)
								}
							}
						)
				}
			}
			.frame(width: size, height: size * 9 / 16)
			.clipShape(RoundedRectangle(cornerRadius: 6))
			.overlay(
				RoundedRectangle(cornerRadius: 6)
					.stroke(Color.secondary.opacity(0.3), lineWidth: 0.5)
			)

			Text(url.lastPathComponent)
				.font(.caption2)
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.truncationMode(.middle)
				.frame(width: size)
		}
		.help(url.path)
		.task {
			await loadPosterFrame()
		}
	}

	private func loadPosterFrame() async {
		guard image == nil else { return }
		let targetURL = url
		let targetSize = size
		let frame = await Task.detached(priority: .userInitiated) { () -> NSImage? in
			let asset = AVURLAsset(url: targetURL)
			let generator = AVAssetImageGenerator(asset: asset)
			generator.appliesPreferredTrackTransform = true
			generator.maximumSize = CGSize(width: targetSize * 2, height: targetSize * 2)
			generator.requestedTimeToleranceBefore = .zero
			generator.requestedTimeToleranceAfter = .zero
			do {
				let cgImage = try generator.copyCGImage(
					at: CMTime(seconds: 0, preferredTimescale: 600),
					actualTime: nil
				)
				return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
			} catch {
				// 首帧解码失败（损坏文件 / 无视频轨）→ 保留占位图，不中断列表展示
				return nil
			}
		}.value
		await MainActor.run {
			self.image = frame
			self.isLoading = false
		}
	}
}
