//
//  ContentView.swift
//  WB_client
//
//  Created by Alan R on 30.03.2026.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var session: SessionManager

    var body: some View {
        Group {
            if session.isLoggedIn {
                TabView {
                    DashboardView(networkManager: session.networkManager)
                        .tabItem {
                            Label("Поиск", systemImage: "chart.line.uptrend.xyaxis")
                        }

                    AutoAcceptZoneView(networkManager: session.networkManager)
                        .tabItem {
                            Label("Авто", systemImage: "map")
                        }

                    AcceptedTasksView(networkManager: session.networkManager)
                        .tabItem {
                            Label("Принятые", systemImage: "checklist")
                        }

                    CourierWalletView(networkManager: session.networkManager)
                        .tabItem {
                            Label("Кошелек", systemImage: "wallet.pass")
                        }
                }
                .environmentObject(session)
            } else {
                AuthView()
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(SessionManager())
}
