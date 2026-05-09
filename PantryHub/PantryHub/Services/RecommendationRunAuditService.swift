import Foundation
import Supabase

enum RecommendationRunAuditService {

    static func record(_ run: GenerationRunRecord) async {
        guard let client = SupabaseService.client else { return }

        let row = RecommendationRunInsertRow(
            user_id: run.userId,
            generated_date: run.generatedDate,
            mood: run.mood,
            generation_type: run.generationType.rawValue,
            source: run.source.rawValue,
            status: run.status,
            exact_candidate_count: run.exactCandidateCount,
            substitution_candidate_count: run.substitutionCandidateCount,
            fallback_candidate_count: run.fallbackCandidateCount,
            failure_reason: run.failureReason
        )

        do {
            try await client
                .from("recommendation_generation_runs")
                .insert(row)
                .execute()
        } catch {
            print("[RecommendationRunAudit] Skipped audit write: \(error)")
        }
    }
}

private struct RecommendationRunInsertRow: Codable {
    let user_id: String
    let generated_date: String
    let mood: String
    let generation_type: String
    let source: String
    let status: String
    let exact_candidate_count: Int
    let substitution_candidate_count: Int
    let fallback_candidate_count: Int
    let failure_reason: String?
}
