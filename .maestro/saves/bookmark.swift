// Prints a bookmark of a folder in the form a launch argument takes. Stands in
// for picking the save folder of another emulator app in the Files dialog.
import Foundation

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
print("<" + (try folder.bookmarkData()).map { String(format: "%02x", $0) }.joined() + ">")
