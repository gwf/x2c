import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

let qr = CIFilter.qrCodeGenerator()
qr.message = Data(CommandLine.arguments[1].utf8)
let image = qr.outputImage!
let rect = image.extent.insetBy(dx: -4, dy: -4)
let board = image.composited(over: CIImage(color: .white).cropped(to: rect))
    .transformed(by: CGAffineTransform(scaleX: 10, y: 10))
try CIContext().writePNGRepresentation(of: board, to: URL(fileURLWithPath: CommandLine.arguments[2]),
                                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
