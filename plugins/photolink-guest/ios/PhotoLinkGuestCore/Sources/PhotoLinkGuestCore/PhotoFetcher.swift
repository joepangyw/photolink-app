import Foundation

/// Fetches photos for one save or share with its own URLSession, within a DownloadBudget:
/// - bytes are counted as they arrive, and a photo over its cap (or a call over its own) stops at
///   once, its partial file deleted; nothing more is fetched once the call is over its cap or time;
/// - each photo has its timer, from its start to its end (not between reads);
/// - the session's own delegate is the redirect check: redirects go only to PhotoLink's photo hosts.
/// Call `finish()` when done (the session holds on to its delegate until then).
public final class PhotoFetcher: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct Job {
        let task: URLSessionDataTask
        let file: URL
        let handle: FileHandle
        let counter: PhotoCounter
        let started: Date
        let done: (URL?) -> Void
        var ok = false
        var stopped = false
    }

    private let budget: DownloadBudget
    /// Every delegate call and every change to `jobs` happens on this queue, one at a time
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private var session: URLSession!
    private var jobs: [Int: Job] = [:]
    private var checkedRedirects = 0

    public init(budget: DownloadBudget, configuration: URLSessionConfiguration = .ephemeral) {
        self.budget = budget
        super.init()
        configuration.timeoutIntervalForResource = budget.limits.maxPhotoSeconds
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    /// How many redirects the check has looked at
    public var redirectsChecked: Int {
        var count = 0
        queue.addOperations([BlockOperation { count = self.checkedRedirects }], waitUntilFinished: true)
        return count
    }

    /// The photo at `url`, written to `file`, or nil (the file is then removed)
    public func fetch(_ url: URL, to file: URL) async -> URL? {
        guard PhotoFiles.allowed(url) else { return nil }
        if budget.stopped(now: Date()) {
            if budget.worst != .tooMuch { budget.note(.tooSlow) }
            return nil
        }
        return await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
            queue.addOperation {
                guard FileManager.default.createFile(atPath: file.path, contents: nil),
                      let handle = try? FileHandle(forWritingTo: file) else {
                    continuation.resume(returning: nil)
                    return
                }
                let task = self.session.dataTask(with: url)
                let started = Date()
                self.jobs[task.taskIdentifier] = Job(
                    task: task, file: file, handle: handle, counter: self.budget.photo(), started: started,
                    done: { continuation.resume(returning: $0) }
                )
                // The photo's whole time: its own minute, or what's left of the call
                let left = max(0, self.budget.timeLeft(photoStarted: started, now: started))
                let id = task.taskIdentifier
                DispatchQueue.global().asyncAfter(deadline: .now() + left) { [weak self] in
                    self?.queue.addOperation { self?.stop(id, because: .tooSlow) }
                }
                task.resume()
            }
        }
    }

    /// Stops every fetch still going and lets the session go
    public func finish() {
        session.invalidateAndCancel()
    }

    /// On the queue: stops one photo for a limit
    private func stop(_ id: Int, because limit: DownloadLimit) {
        guard var job = jobs[id], !job.stopped else { return }
        job.stopped = true
        jobs[id] = job
        budget.note(limit)
        job.task.cancel()
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        checkedRedirects += 1
        if let url = request.url, PhotoFiles.allowed(url) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }

    public func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let id = dataTask.taskIdentifier
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            completionHandler(.cancel)
            return
        }
        // Said to be over the cap before any of it arrives
        if response.expectedContentLength > budget.limits.maxPhotoBytes {
            budget.note(.photoTooLarge)
            completionHandler(.cancel)
            return
        }
        jobs[id]?.ok = true
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let id = dataTask.taskIdentifier
        guard let job = jobs[id], !job.stopped else { return }
        if let limit = job.counter.add(Int64(data.count)) {
            stop(id, because: limit)
            // Over the call's cap: every other photo stops too
            if limit == .tooMuch {
                for other in jobs.keys where other != id { stop(other, because: .tooMuch) }
            }
            return
        }
        if budget.timeLeft(photoStarted: job.started, now: Date()) <= 0 {
            stop(id, because: .tooSlow)
            return
        }
        do {
            try job.handle.write(contentsOf: data)
        } catch {
            jobs[id]?.ok = false
            stop(id, because: .tooSlow)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let job = jobs.removeValue(forKey: task.taskIdentifier) else { return }
        try? job.handle.close()
        if error == nil, job.ok, !job.stopped {
            job.done(job.file)
        } else {
            if let error = error as? URLError, error.code == .timedOut { budget.note(.tooSlow) }
            try? FileManager.default.removeItem(at: job.file)
            job.done(nil)
        }
    }
}
