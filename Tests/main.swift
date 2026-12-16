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
let bracket = try ev.bracket(1)
precondition(bracket == [-200,-100,0])
precondition((try? ev.bracket(2)) == nil)
print("Bracketing tests passed")

for flags in 0..<32 {
    let allow = LinkPolicy.recoverable(enabled:flags&1 != 0,serial:flags&2 == 0 ? "" : "A",recording:flags&4 != 0,sequence:flags&8 != 0,background:flags&16 != 0)
    precondition(allow == (flags == 3))
}
precondition(!LinkPolicy.matches(expected:"A",actual:"B"))
precondition(!LinkPolicy.matches(expected:" ",actual:" "))
var gate = ReleaseGate()
precondition(gate.admit(0,busy:false))
for t in 1...60 { precondition(!gate.admit(Double(t)/100,busy:false)) }
precondition(!gate.admit(1,busy:true))
precondition(gate.admit(1.1,busy:false))
precondition((try? LinkPolicy.advance(0,offset:0,total:2)) == nil)
precondition((try? LinkPolicy.advance(3,offset:0,total:2)) == nil)
precondition((try? LinkPolicy.advance(1,offset:3,total:2)) == nil)
var offset: UInt64 = 0
let total: UInt64 = 9_452_135_000
while offset < total { offset = try LinkPolicy.advance(Int(min(1048576,total-offset)),offset:offset,total:total) }
precondition(offset == total)
print("Recovery, release debounce and 64-bit transfer tests passed")
