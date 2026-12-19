import SwiftUI

// The Command Line Tools toolchain ships without the SwiftUI macro plugin, so
// `@State` can't be expanded there. This wrapper gives the same view-owned
// storage on top of StateObject, letting the app build without full Xcode.
final class StateBox<V>: ObservableObject {
    @Published var value: V
    init(_ v: V) { value = v }
}

@propertyWrapper
struct LocalState<V>: DynamicProperty {
    @StateObject private var box: StateBox<V>
    init(wrappedValue: @autoclosure @escaping () -> V) {
        _box = StateObject(wrappedValue: StateBox(wrappedValue()))
    }
    var wrappedValue: V {
        get { box.value }
        nonmutating set { box.value = newValue }
    }
    var projectedValue: Binding<V> {
        let b = box
        return Binding(get: { b.value }, set: { b.value = $0 })
    }
}
