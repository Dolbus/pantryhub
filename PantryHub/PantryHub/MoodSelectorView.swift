import SwiftUI

struct MoodSelectorView: View {
    let selectedMood: Mood
    var onSelect: (Mood) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Mood.allCases) { mood in
                moodPill(mood)
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 12)
    }

    private func moodPill(_ mood: Mood) -> some View {
        let isSelected = selectedMood == mood
        return Button {
            onSelect(mood)
        } label: {
            HStack(spacing: 6) {
                Text(mood.emoji)
                    .font(.system(size: 16))
                Text(mood.label)
                    .font(.phCaptionMed)
                    .foregroundStyle(isSelected ? .white : Color.phTextSecond)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .background(isSelected ? Color.phGreen : Color.phCard)
            .cornerRadius(Theme.chipCorner)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.chipCorner)
                    .strokeBorder(isSelected ? Color.clear : Color.phBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mood.label) mood")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.impact(weight: .light), trigger: selectedMood)
    }
}

#Preview {
    MoodSelectorView(selectedMood: .normal)
        .background(Color.white)
}
