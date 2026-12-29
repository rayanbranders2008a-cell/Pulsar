//
//  PulsarApp.swift
//  Pulsar
//
//  Created by Rayan on 28/12/2026.
//

import SwiftUI

@main
struct PulsarApp: App {
    @State private var player = Player()

    @State private var music = Streaming()

    var body: some Scene {
        WindowGroup {
            ContentView().environment(player).environment(music)
        }
    }
}
