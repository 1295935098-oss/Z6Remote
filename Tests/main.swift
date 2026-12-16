import Foundation
let ev = try Setting(0x5010,Data([16,80,3,0,1,0,0,156,255,1,56,255,200,0,100,0]))
precondition(ev.current == -100 && ev.options == [-200,-100,0,100,200])
let out = try ev.encode(-200)
precondition(out == Data([56,255]))
precondition((try? ev.encode(11)) == nil)
let raw = Data([5,208,1,0,2,0,1,1,2,2,3,0,1,2,3])
let af = try Setting(0x1d005,raw)
precondition(af.options == [1,2,3])
for i in 0..<raw.count { precondition((try? Setting(0x1d005,raw.prefix(i))) == nil) }
precondition((try? Setting(0xd005,raw)) == nil)
var locked = raw
locked[6] = 0
let ro = try Setting(0x1d005,locked)
precondition((try? ro.encode(2)) == nil)
print("Descriptor tests passed")

let identity = "LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1"
let lut = try Cube(identity)
precondition(lut.bytes.count == 128)
precondition((try? Cube(identity + "\n1 1 1")) == nil)
precondition((try? Cube("LUT_3D_SIZE 65\nNaN 0 0")) == nil)
print("LUT tests passed")
let textProp = try Setting(0x5003,Data([3,80,255,255,1,0,2,65,0,0,0,2,2,0,2,65,0,0,0,2,66,0,0,0]))
let textResult = try textProp.encode(1)
precondition(textProp.current == 0 && textResult == Data([2,66,0,0,0]))
print("PTP string enumeration passed")
