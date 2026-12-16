// Z6Remote modification: append to NativeCameraSession.swift for descriptor access.
#if canImport(Darwin) && canImport(os)
extension NativeCameraSession {
    public func z6Descriptor(_ key: UInt32) async throws -> Data {
        let op: PTPOperationCode = key > 65535 ? .getDevicePropDescEx : .getDevicePropDesc
        let r = try await transact(operationCode: op, parameters: [key], dataPhase: .dataIn)
        guard r.operationResponse.responseCode == .ok else {
            throw NativeCameraSessionError.operationRejected(op, r.operationResponse.responseCode)
        }
        return r.data
    }
    public func z6Set(_ key: UInt32, bytes: Data) async throws {
        let op: PTPOperationCode = key > 65535 ? .setDevicePropValueEx : .setDevicePropValue
        let r = try await transact(operationCode: op, parameters: [key], dataPhase: .dataOut, dataOut: bytes)
        guard r.operationResponse.responseCode == .ok else {
            throw NativeCameraSessionError.operationRejected(op, r.operationResponse.responseCode)
        }
    }
}
#endif
