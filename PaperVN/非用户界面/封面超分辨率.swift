import CoreImage
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

/// 只有 MAL 的封面可用时，下载后用系统的超分辨率（VideoToolbox，iOS 26 与 macOS 26 起）放大 4 倍。
///
/// - 只处理 MAL 的图片，见 `作品封面`。结果存在缓存目录里，同一张图只处理一次。
/// - 系统的模型第一次用时要下载（约 10 秒，由系统管理）；下载好之前、模拟器上和 iOS 18 上返回原图。
/// - 一次只处理一张，免得同时占用太多内存。
/// - 只给详情页铺满顶部的封面用；列表里的小封面原图就够了，不处理（免得详情页的封面排在一堆小封面后面）。
/// - 处理完之前先显示高斯模糊的原图（`模糊预览`），处理完再换成清楚的图，不会先显示原图再突然变清楚。
actor 封面超分辨率 {
    static let shared = 封面超分辨率()

    /// 系统的超分辨率只支持 4 倍；原图已经够大的不处理。
    nonisolated private static let 放大倍数 = 4
    private static let 最大原图边长 = 900

    private enum 模型状态 { case 未知, 下载中, 就绪, 不可用 }
    private var 状态: 模型状态 = .未知
    private var 上一个任务: Task<Void, Never>?
    private var 进行中: [URL: Task<Data?, Never>] = [:]

    nonisolated private static let 缓存目录: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("封面超分辨率", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    nonisolated private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// 这台设备能不能做超分辨率（模型还没下载好时也算能，处理时会先下载）。
    nonisolated static var 可用: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        guard #available(iOS 26.0, macOS 26.0, *) else { return false }
        return VTSuperResolutionScalerConfiguration.isSupported
            && VTSuperResolutionScalerConfiguration.supportedScaleFactors.contains(放大倍数)
        #endif
    }

    /// 需要先显示模糊预览、再等处理结果的图片：MAL 的、这台设备能处理、还没有处理过。
    nonisolated static func 需要等待处理(_ url: URL) -> Bool {
        作品封面.是MAL图片(url) && 可用 && !FileManager.default.fileExists(atPath: 缓存文件(url).path)
    }

    /// 已经处理好的图片数据（在缓存目录里）。
    nonisolated static func 已处理(_ url: URL) -> Data? {
        try? Data(contentsOf: 缓存文件(url))
    }

    /// 处理完成之前显示的预览：原图加高斯模糊，半径按图片宽度算（425 宽约 9 像素）。
    nonisolated static func 模糊预览(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let input = CIImage(cgImage: image)
        let radius = max(Double(image.width) * 0.02, 4)
        let blurred = input.clampedToExtent()
            .applyingGaussianBlur(sigma: radius)
            .cropped(to: input.extent)
        return ciContext.createCGImage(blurred, from: input.extent)
    }

    nonisolated private static func 缓存文件(_ url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return 缓存目录.appendingPathComponent(digest).appendingPathExtension("heic")
    }

    /// 处理好的图片数据；不需要处理或处理不了时原样返回。
    func 处理(_ data: Data, 地址 url: URL) async -> Data {
        guard 作品封面.是MAL图片(url) else { return data }
        let file = Self.缓存文件(url)
        if let cached = try? Data(contentsOf: file) { return cached }
        #if targetEnvironment(simulator)
        return data
        #else
        guard #available(iOS 26.0, macOS 26.0, *) else { return data }
        // 同一张图正在处理时等它的结果
        if let running = 进行中[url] { return await running.value ?? data }
        // 排队：前一张处理完再处理这一张
        let previous = 上一个任务
        let task = Task<Data?, Never> {
            await previous?.value
            guard let result = await self.放大(data) else { return nil }
            try? result.write(to: file, options: .atomic)
            return result
        }
        进行中[url] = task
        上一个任务 = Task { _ = await task.value }
        let result = await task.value
        进行中[url] = nil
        return result ?? data
        #endif
    }

    #if !targetEnvironment(simulator)
    @available(iOS 26.0, macOS 26.0, *)
    private func 放大(_ data: Data) async -> Data? {
        guard 状态 != .不可用,
              VTSuperResolutionScalerConfiguration.isSupported,
              VTSuperResolutionScalerConfiguration.supportedScaleFactors.contains(Self.放大倍数),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              max(image.width, image.height) <= Self.最大原图边长, min(image.width, image.height) >= 32,
              let configuration = VTSuperResolutionScalerConfiguration(
                  frameWidth: image.width,
                  frameHeight: image.height,
                  scaleFactor: Self.放大倍数,
                  inputType: .image,
                  usePrecomputedFlow: false,
                  qualityPrioritization: .normal,
                  revision: VTSuperResolutionScalerConfiguration.defaultRevision
              )
        else { return nil }

        guard configuration.configurationModelStatus == .ready else {
            准备模型(configuration)
            return nil
        }
        状态 = .就绪

        guard let input = Self.像素缓冲(configuration.sourcePixelBufferAttributes),
              let output = Self.像素缓冲(configuration.destinationPixelBufferAttributes) else { return nil }
        let context = Self.ciContext
        context.render(CIImage(cgImage: image), to: input)

        let processor = VTFrameProcessor()
        do {
            try processor.startSession(configuration: configuration)
            defer { processor.endSession() }
            guard let sourceFrame = VTFrameProcessorFrame(buffer: input, presentationTimeStamp: .zero),
                  let destinationFrame = VTFrameProcessorFrame(buffer: output, presentationTimeStamp: .zero),
                  let parameters = VTSuperResolutionScalerParameters(
                      sourceFrame: sourceFrame,
                      previousFrame: nil,
                      previousOutputFrame: nil,
                      opticalFlow: nil,
                      submissionMode: .random,
                      destinationFrame: destinationFrame
                  )
            else { return nil }
            _ = try await processor.process(parameters: parameters)
        } catch {
            return nil
        }

        let result = CIImage(cvPixelBuffer: output)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let cgImage = context.createCGImage(result, from: result.extent, format: .RGBA8, colorSpace: colorSpace)
        else { return nil }
        return Self.编码(cgImage)
    }

    @available(iOS 26.0, macOS 26.0, *)
    private func 准备模型(_ configuration: VTSuperResolutionScalerConfiguration) {
        guard 状态 == .未知, configuration.configurationModelStatus == .downloadRequired else { return }
        状态 = .下载中
        configuration.downloadConfigurationModel { [weak self] _ in
            // 回调里的错误不可靠（下载成功时也会报错），以模型状态为准
            let ready = configuration.configurationModelStatus == .ready
            Task { await self?.模型下载结束(ready) }
        }
    }

    private func 模型下载结束(_ ready: Bool) {
        状态 = ready ? .就绪 : .不可用
    }

    private static func 像素缓冲(_ attributes: [String: Any]) -> CVPixelBuffer? {
        guard let width = attributes[kCVPixelBufferWidthKey as String] as? Int,
              let height = attributes[kCVPixelBufferHeightKey as String] as? Int else { return nil }
        let format: OSType
        if let formats = attributes[kCVPixelBufferPixelFormatTypeKey as String] as? [NSNumber], let first = formats.first {
            format = first.uint32Value
        } else if let value = attributes[kCVPixelBufferPixelFormatTypeKey as String] as? NSNumber {
            format = value.uint32Value
        } else {
            return nil
        }
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, attributes as CFDictionary, &buffer)
        return buffer
    }
    #endif

    private static func 编码(_ image: CGImage) -> Data? {
        for type in [UTType.heic, .jpeg] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            if CGImageDestinationFinalize(destination) { return data as Data }
        }
        return nil
    }
}
