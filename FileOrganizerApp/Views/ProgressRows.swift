import SwiftUI

// Rows shared by the organizer and the duplicate scan.

struct ResultRow: View {
    let title: String
    let value: String
    
    var body: some View {
        HStack {
            Text(title)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.caption)
    }
}

struct ActivityRow: View {
    let activity: ActivityLog
    
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // Activity icon
            Image(systemName: iconName)
                .foregroundColor(iconColor)
                .frame(width: 16, height: 16)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.message)
                    .font(.caption)
                    .foregroundColor(.primary)
                
                Text(timeString)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
    
    private var iconName: String {
        switch activity.type {
        case .info: return "info.circle"
        case .processing: return "arrow.right.circle"
        case .success: return "checkmark.circle"
        case .warning: return "exclamationmark.triangle"
        case .error: return "xmark.circle"
        }
    }
    
    private var iconColor: Color {
        switch activity.type {
        case .info: return .blue
        case .processing: return .orange
        case .success: return .green
        case .warning: return .yellow
        case .error: return .red
        }
    }
    
    private var timeString: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        return formatter.string(from: activity.timestamp)
    }
}

struct ActivityLog: Identifiable {
    let id = UUID()
    let message: String
    let type: ActivityType
    let timestamp: Date
}

enum ActivityType {
    case info
    case processing
    case success
    case warning
    case error
}
