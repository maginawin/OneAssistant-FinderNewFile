import Foundation

// 沙盒内的启动请求要求宿主声明 URL 类型。显式指定宿主，以免路径被发给其他处理程序。
enum FolderRequest {
    private static let scheme = "local-maginawin-finder-new-file"

    static func encode(_ folder: URL) -> URL? {
        guard folder.isFileURL else { return nil }
        var request = URLComponents()
        request.scheme = scheme
        request.host = "create"
        request.path = folder.path
        return request.url
    }

    static func decode(_ url: URL) -> URL? {
        guard let request = URLComponents(url: url, resolvingAgainstBaseURL: false),
              request.scheme == scheme, request.host == "create",
              request.path.hasPrefix("/"), !request.path.utf8.contains(0) else { return nil }
        return URL(fileURLWithPath: request.path, isDirectory: true)
    }
}
