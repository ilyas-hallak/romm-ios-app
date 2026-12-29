/// What logging out and changing the server need from the download queue.
protocol PDownloadCancelling {
    func cancelAll()
    func clearCompleted()
}
