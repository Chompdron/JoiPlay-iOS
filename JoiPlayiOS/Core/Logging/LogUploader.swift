import Foundation

/// Equivalente a `cyou.joiplay.knine.LogUploader`: POST JSON `{"log": "..."}` a knine.php.
enum LogUploader {
    static let endpoint = URL(string: "https://joiplay.net/knine.php")!

    static func upload(_ log: String, completion: @escaping (Bool) -> Void) {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["log": log])
        URLSession.shared.dataTask(with: req) { _, response, error in
            let ok = error == nil && ((response as? HTTPURLResponse)?.statusCode ?? 500) < 400
            DispatchQueue.main.async { completion(ok) }
        }.resume()
    }
}
