/// Which local saves have not made it to the server yet, per ROM and file. A
/// separate record because the last sync run is overwritten by the next one,
/// which may well be about another game.
protocol PPendingUploadStore: AnyObject {
    func hasPendingUpload(romId: Int, file: String) -> Bool
    func setPendingUpload(_ isPending: Bool, romId: Int, file: String)
}
