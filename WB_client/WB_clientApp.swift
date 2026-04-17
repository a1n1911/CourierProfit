//
//  WB_clientApp.swift
//  WB_client
//
//  Created by Alan R on 30.03.2026.
//

import SwiftUI

@main
struct WB_clientApp: App {
    @StateObject private var session = SessionManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
        }
    }
}
