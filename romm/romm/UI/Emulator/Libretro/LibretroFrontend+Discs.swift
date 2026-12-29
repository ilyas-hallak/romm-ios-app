import Foundation

extension LibretroFrontend: PLibretroDiscControl {
    var discCount: Int { Int(discControl?.get_num_images?() ?? 0) }

    var currentDiscIndex: Int { Int(discControl?.get_image_index?() ?? 0) }

    func setTrayOpen(_ open: Bool) -> Bool {
        discControl?.set_eject_state?(open) ?? false
    }

    func selectDisc(at index: Int) -> Bool {
        discControl?.set_image_index?(UInt32(index)) ?? false
    }

    func setDiscFile(_ path: String, at index: Int) -> Bool {
        path.withCString { cPath in
            var info = LibretroABI.GameInfo(path: cPath, data: nil, size: 0, meta: nil)
            return withUnsafePointer(to: &info) {
                discControl?.replace_image_index?(UInt32(index), UnsafeRawPointer($0)) ?? false
            }
        }
    }

    func addDiscSlot() -> Bool {
        discControl?.add_image_index?() ?? false
    }
}
