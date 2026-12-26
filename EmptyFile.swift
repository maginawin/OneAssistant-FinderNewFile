import Foundation
import Darwin

enum EmptyFile {
    enum Failure: LocalizedError {
        case write(Int32)

        var errorDescription: String? {
            switch self {
            case .write(EACCES), .write(EPERM), .write(EROFS): return "无法写入此文件夹，请检查访问权限或换一个文件夹。"
            case .write(ENOENT), .write(ENOTDIR): return "原文件夹已不可用，请重新打开目标文件夹。"
            case .write(ENAMETOOLONG): return "文件夹路径太长，请换一个文件夹。"
            case .write(let code): return NSError(domain: NSPOSIXErrorDomain, code: Int(code)).localizedDescription
            }
        }
    }

    static func create(in folder: URL) throws -> URL {
        guard folder.isFileURL else { throw Failure.write(ENOTDIR) }
        // 只创建固定名称的空文件。用排他创建同时处理重名和并发。
        var number = 1
        while true {
            let candidate = number == 1 ? "未命名" : "未命名 \(number)"
            let file = folder.appendingPathComponent(candidate, isDirectory: false)
            let fd = open(file.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o666)
            if fd >= 0 {
                guard close(fd) == 0 else { throw Failure.write(errno) }
                return file
            }
            let code = errno
            guard code == EEXIST else { throw Failure.write(code) }
            number += 1
        }
    }
}
