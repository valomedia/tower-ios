//
// Copyright (c) 2024-2026 valo.media GmbH
// All rights reserved.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as
// published by the Free Software Foundation, either version 3 of the
// License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import Foundation

// MARK: AssistanceSessionState

/// An enum representing the lifecycle of an assistance session.
///
enum AssistanceSessionState: CustomStringConvertible {

    /// No session has been started.
    ///
    case none

    /// The app is registering an assistance reuest with the backend and connecting to ACS.
    ///
    case initializing

    /// The app is waiting for an assistant to respond to the assistance reuest.
    ///
    case waiting

    /// An assistant has accepted the request and is being connected to the user.
    ///
    case connecting

    /// The user is currently speaking to the assistant.
    ///
    case connected

    /// The assistant has put the user on hold.
    ///
    case onHold

    /// The assistance session has ended.
    ///
    case disconnected

    /// A description of the state in English.
    /// 
    var description: String {
        switch self {
        case .none: return ""
        case .initializing: return "Establishing session…"
        case .waiting: return "Waiting for assistance…"
        case .connecting: return "Connecting call…"
        case .connected: return "Connected"
        case .onHold: return "On hold…"
        case .disconnected: return "Call ended"
        }
    }

    /// A description of the state in the current app language.
    ///
    var localizedDescription: String {
        switch self {
        case .none: return ""
        case .initializing: return NSLocalizedString("Verbindung herstellen…", comment: "Session status")
        case .waiting: return NSLocalizedString("Warten auf Assistenz…", comment: "Session status")
        case .connecting: return NSLocalizedString("Anrufaufbau…", comment: "Session status")
        case .connected: return NSLocalizedString("Verbunden", comment: "Session status")
        case .onHold: return NSLocalizedString("Anruf wird gehalten…", comment: "Session status")
        case .disconnected: return NSLocalizedString("Verbindung getrennt", comment: "Session status")
        }
    }

}
