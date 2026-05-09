import SwiftUI

// MARK: - Mood

enum Mood: String, CaseIterable, Codable, Identifiable {
    case tired   = "tired"
    case normal  = "normal"
    case cooking = "cooking"
    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .tired:   return "😴"
        case .normal:  return "😊"
        case .cooking: return "🔥"
        }
    }

    var label: String {
        switch self {
        case .tired:   return "Tired"
        case .normal:  return "Normal"
        case .cooking: return "Cooking"
        }
    }

    func cookTimeRange(centerOverride: Int? = nil) -> CookTimeRange {
        guard let center = centerOverride else {
            switch self {
            case .tired:   return CookTimeRange(min: 0, max: 19)
            case .normal:  return CookTimeRange(min: 20, max: 45)
            case .cooking: return CookTimeRange(min: 46, max: .max)
            }
        }
        let halfBelow = center - 12
        let halfAbove = center + 13
        switch self {
        case .tired:   return CookTimeRange(min: 0, max: halfBelow - 1)
        case .normal:  return CookTimeRange(min: halfBelow, max: halfAbove)
        case .cooking: return CookTimeRange(min: halfAbove + 1, max: .max)
        }
    }
}

// MARK: - Cook Time Range

struct CookTimeRange {
    let min: Int
    let max: Int

    func contains(_ minutes: Int) -> Bool {
        minutes >= min && minutes <= max
    }
}

// MARK: - Expiry Band

enum ExpiryBand: Int, Comparable, CaseIterable {
    case critical = 4
    case high     = 3
    case medium   = 2
    case low      = 1

    static func < (lhs: ExpiryBand, rhs: ExpiryBand) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    static func band(for expiryDate: Date?) -> ExpiryBand {
        guard let expiry = expiryDate else { return .low }
        let days = Calendar.current.dateComponents([.day], from: .now, to: expiry).day ?? 999
        if days <= 1 { return .critical }
        if days <= 3 { return .high }
        if days <= 7 { return .medium }
        return .low
    }
}

// MARK: - User Preference Item (from user_preference_items table)

struct UserPreferenceItem: Identifiable, Codable {
    var id: UUID = UUID()
    var userId: String
    var preferenceValue: String
    var constraintType: String
    var severity: String
    var addedVia: String = "onboarding"

    var isHardBlock: Bool {
        severity == "s1_hard_block" || severity == "s2_intolerant"
    }

    var isSoftAvoid: Bool {
        severity == "s3_soft_avoid"
    }
}

// MARK: - User Preferences

struct UserPreferences: Codable {
    var allergens: [String] = []
    var dietaryPreferences: [String] = []

    static let commonAllergens = [
        "Nuts", "Dairy", "Gluten", "Shellfish", "Eggs", "Soy", "Fish", "Sesame"
    ]

    static let commonDietary = [
        "Vegetarian", "Vegan", "Pescatarian", "Keto", "Paleo", "Halal", "Kosher"
    ]
}

// MARK: - Recipe Interaction

enum InteractionType: String, Codable {
    case tap  = "tap"
    case save = "save"
    case cook = "cook"
}

struct RecipeInteraction: Identifiable, Codable {
    var id: UUID = UUID()
    var userId: String
    var recipeId: UUID
    var recipeName: String
    var interactionType: InteractionType
    var createdAt: Date = .now
}

// MARK: - Cooked Recipe Entry

struct CookedRecipeEntry: Identifiable, Codable {
    var id: UUID = UUID()
    var userId: String = ""
    var recipeId: UUID
    var recipeName: String
    var cookedAt: Date = .now
    var emojiCover: String = "🍳"
    var imageUrl: String?
    var cookTime: String = "30 min"
    var rating: Int?

    var timeAgoText: String {
        let days = Calendar.current.dateComponents([.day], from: cookedAt, to: .now).day ?? 0
        if days == 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        return "\(days) days ago"
    }
}

// MARK: - Tab Greetings

struct TabGreetings {
    var pantryGreeting: String = ""
    var recipesGreeting: String = ""
    var savedGreeting: String = ""

    static let defaultPantryPlaceholder = "Ask about your pantry or find a recipe..."
    static let defaultRecipesPlaceholder = "What are you craving tonight?"
    static let defaultSavedPlaceholder = "Search your saved recipes or ask for something new..."

    func greeting(for tab: MainTabView.Tab) -> String {
        switch tab {
        case .pantry:  return pantryGreeting
        case .recipes: return recipesGreeting
        case .myKitchen: return savedGreeting
        }
    }

    static func placeholder(for tab: MainTabView.Tab) -> String {
        switch tab {
        case .pantry:  return defaultPantryPlaceholder
        case .recipes: return defaultRecipesPlaceholder
        case .myKitchen: return defaultSavedPlaceholder
        }
    }
}

// MARK: - Enums

enum PantryLocation: String, CaseIterable, Identifiable, Codable {
    case unassigned = "Unassigned"
    case fridge    = "Fridge"
    case freezer  = "Freezer"
    case pantry   = "Pantry"
    case shelf    = "Shelves"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .unassigned: return "questionmark.circle"
        case .fridge:     return "refrigerator"
        case .freezer:    return "snowflake"
        case .pantry:     return "cabinet"
        case .shelf:      return "shippingbox"
        }
    }
}

enum ItemCategory: String, CaseIterable, Identifiable, Codable {
    case meat      = "Meat"
    case seafood   = "Seafood"
    case dairy     = "Dairy"
    case bakery    = "Bakery"
    case leftovers = "Leftovers"
    case produce   = "Produce"
    case beverages = "Beverages"
    case snacks    = "Snacks"
    case other     = "Other"
    var id: String { rawValue }

    static let supabaseSafeCases: [ItemCategory] = [
        .meat, .seafood, .dairy, .bakery, .leftovers, .produce, .beverages, .snacks
    ]

    var supabaseSafeValue: String {
        self == .other ? ItemCategory.produce.rawValue : rawValue
    }

    var icon: String {
        switch self {
        case .meat:      return "fork.knife"
        case .seafood:   return "fish"
        case .dairy:     return "cup.and.saucer"
        case .bakery:    return "birthday.cake"
        case .leftovers: return "takeoutbag.and.cup.and.straw"
        case .produce:   return "leaf"
        case .beverages: return "wineglass"
        case .snacks:    return "popcorn"
        case .other:     return "tray.fill"
        }
    }
    var color: Color {
        switch self {
        case .meat:      return Color(hex: "#E53935")
        case .seafood:   return Color(hex: "#1565C0")
        case .dairy:     return Color(hex: "#F9A825")
        case .bakery:    return Color(hex: "#A1887F")
        case .leftovers: return Color(hex: "#7B1FA2")
        case .produce:   return Color(hex: "#2E7D32")
        case .beverages: return Color(hex: "#0277BD")
        case .snacks:    return Color(hex: "#EF6C00")
        case .other:     return Color(hex: "#78909C")
        }
    }
}

// MARK: - PantryItem

struct PantryUnit: Identifiable, Codable {
    var id = UUID()
    var fullness: Double        // 0.0 – 1.0
    var isOpened: Bool
}

struct PantryItem: Identifiable, Codable {
    var id = UUID()
    var name: String
    var brand: String
    var category: ItemCategory
    var location: PantryLocation
    var units: [PantryUnit]
    var expiryDate: Date?
    var emojiRepresentation: String
    var silhouetteSymbol: String   // SF Symbol for silhouette
    var imageUrl: String? = nil     // Optional product/brand image URL

    var totalUnits: Int { units.count }
    var primaryUnit: PantryUnit { units.first ?? PantryUnit(fullness: 0, isOpened: false) }

    enum CodingKeys: String, CodingKey {
        case id, name, brand, category, location, units, expiryDate
        case emojiRepresentation, silhouetteSymbol, imageUrl
    }
}

// MARK: - Scan Results

struct ScanResult: Identifiable {
    var id = UUID()
    var productName: String
    var brand: String
    var category: ItemCategory
    var location: PantryLocation
    var confidence: Double        // 0.0 – 1.0
    var isSelected: Bool = true
    var fullness: Double = 1.0
    var emojiRepresentation: String

    /// Non-destructive flag set by `VisionService.flagPotentialDuplicates`
    /// when this result's product name is a complete word-set subset of
    /// another result's name AND no type-changing qualifier (flavor / fat
    /// content / dairy alternative / variety) distinguishes them. The UI
    /// surfaces this as an advisory; both items remain independently
    /// selectable. We never silently merge pantry data.
    var potentialDuplicateOfName: String? = nil
}

// MARK: - Chat Turn (multi-turn Gemini conversation)

struct ChatTurn {
    let role: String
    let text: String
}

// MARK: - Recipe / Chat

enum MessageSender { case user, assistant }

struct RecipeMessage: Identifiable {
    var id = UUID()
    var text: String
    var sender: MessageSender
    var timestamp: Date = .now
    var suggestedRecipe: SuggestedRecipe? = nil
    var suggestedRecipes: [SuggestedRecipe]? = nil
    var deductionItems: [DeductionItem]? = nil
    var greetingOptions: [(label: String, action: String)]? = nil
    var checklistActions: [ChecklistAction]? = nil
}

// MARK: - Checklist Action

enum ChecklistActionType: String {
    case complete, uncheck, addStep = "add_step"
}

struct ChecklistAction {
    let type: ChecklistActionType
    let stepIndex: Int?
    let stepText: String?
}

extension RecipeMessage {
    var showsRecipeSuggestion: Bool { suggestedRecipe != nil || !(suggestedRecipes?.isEmpty ?? true) }
}

enum MealType: String, CaseIterable, Codable {
    case breakfast = "Breakfast"
    case lunch = "Lunch"
    case dinner = "Dinner"
    case snacks = "Snacks"
    case other = "Other"

    /// Meal types shown on the discovery feed (excludes snacks and other)
    static var feedCategories: [MealType] { [.breakfast, .lunch, .dinner] }

    var tabLabel: String {
        switch self {
        case .breakfast: return "🌅 Breakfast"
        case .lunch:     return "☀️ Lunch"
        case .dinner:    return "🌙 Dinner"
        case .snacks:    return "🍎 Snacks"
        case .other:     return rawValue
        }
    }
}

enum RecipeSource: String, Codable {
    case aiDaily = "ai_daily"
    case aiRecommended = "ai_recommended"
    case custom  = "custom"
}

enum RecommendationGenerationType: String, Codable {
    case recommended = "recommended"
    case sectionBreakfast = "section_breakfast"
    case sectionLunch = "section_lunch"
    case sectionDinner = "section_dinner"
}

enum RecommendationConfidenceTier: String, Codable {
    case exact = "exact"
    case substitution = "substitution"
    case fallback = "fallback"
}

enum RecommendationGenerationSource: String, Codable {
    case onDemand = "on_demand"
    case iosBackgroundRefresh = "ios_bg_refresh"
    case backendCron = "backend_cron"
}

// MARK: - Feed Recipe (discovery page)

struct FeedRecipe: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var cookTime: String
    var matchPercent: Int
    var emojiCover: String
    var imageUrl: String?
    var imageValidated: Bool
    var photographerName: String?
    var photographerUrl: String?
    var mealType: MealType
    var source: RecipeSource
    var generatedDate: Date
    var description: String
    var difficulty: String
    var ingredients: [RecipeIngredient]
    var steps: [String]
    var deductionItems: [DeductionItem]
    var substitutions: [String]
    var tags: [String]
    var mood: String?
    var imageSearchQuery: String?
    var sourceUrl: String?
    var sectionRank: Int?
    var generationType: RecommendationGenerationType?
    var confidenceTier: RecommendationConfidenceTier
    var missingIngredientCount: Int
    var missingIngredientsSummary: String?
    var approvedSubstitutionsSummary: String?
    var generationSource: RecommendationGenerationSource?
    var generationVersion: Int

    init(id: UUID = UUID(), name: String, cookTime: String, matchPercent: Int, emojiCover: String,
         imageUrl: String? = nil, imageValidated: Bool = false,
         photographerName: String? = nil, photographerUrl: String? = nil,
         mealType: MealType,
         source: RecipeSource = .aiDaily, generatedDate: Date = .now, description: String = "",
         difficulty: String = "EASY", ingredients: [RecipeIngredient] = [], steps: [String] = [],
         deductionItems: [DeductionItem] = [], substitutions: [String] = [], tags: [String] = [],
         mood: String? = nil, sectionRank: Int? = nil,
         generationType: RecommendationGenerationType? = nil,
         confidenceTier: RecommendationConfidenceTier = .exact,
         missingIngredientCount: Int = 0,
         missingIngredientsSummary: String? = nil,
         approvedSubstitutionsSummary: String? = nil,
         generationSource: RecommendationGenerationSource? = nil,
         generationVersion: Int = 1) {
        self.id = id
        self.name = name
        self.cookTime = cookTime
        self.matchPercent = matchPercent
        self.emojiCover = emojiCover
        self.imageUrl = imageUrl
        self.imageValidated = imageValidated
        self.photographerName = photographerName
        self.photographerUrl = photographerUrl
        self.mealType = mealType
        self.source = source
        self.generatedDate = generatedDate
        self.description = description
        self.difficulty = difficulty
        self.ingredients = ingredients
        self.steps = steps
        self.deductionItems = deductionItems
        self.substitutions = substitutions
        self.tags = tags
        self.mood = mood
        self.sectionRank = sectionRank
        self.generationType = generationType
        self.confidenceTier = confidenceTier
        self.missingIngredientCount = missingIngredientCount
        self.missingIngredientsSummary = missingIngredientsSummary
        self.approvedSubstitutionsSummary = approvedSubstitutionsSummary
        self.generationSource = generationSource
        self.generationVersion = generationVersion
    }

    var asSuggestedRecipe: SuggestedRecipe {
        SuggestedRecipe(
            id: id, name: name, cookTime: cookTime, matchPercent: matchPercent,
            emojiCover: emojiCover, imageUrl: imageUrl,
            photographerName: photographerName, photographerUrl: photographerUrl,
            difficulty: difficulty, source: source.rawValue,
            ingredients: ingredients, steps: steps,
            deductionItems: deductionItems, substitutions: substitutions, tags: tags
        )
    }

    static func from(_ suggested: SuggestedRecipe, mealType: MealType = .other,
                     imageUrl: String? = nil, description: String = "") -> FeedRecipe {
        FeedRecipe(
            id: suggested.id, name: suggested.name, cookTime: suggested.cookTime,
            matchPercent: suggested.matchPercent, emojiCover: suggested.emojiCover,
            imageUrl: imageUrl,
            photographerName: suggested.photographerName,
            photographerUrl: suggested.photographerUrl,
            mealType: mealType, source: .custom,
            description: description, difficulty: "MEDIUM",
            ingredients: suggested.ingredients, steps: suggested.steps,
            deductionItems: suggested.deductionItems,
            substitutions: suggested.substitutions, tags: suggested.tags
        )
    }
}

struct SavedRecipe: Identifiable, Codable {
    var id = UUID()
    var name: String
    var cookTime: String
    var servings: Int
    var tags: [String]
    var emojiCover: String
    var matchPercent: Int
    var mealType: MealType
    var source: String
    var ingredients: [RecipeIngredient]
    var steps: [String]
    var deductionItems: [DeductionItem]
    var substitutions: [String]

    init(id: UUID = UUID(), name: String, cookTime: String, servings: Int = 2, tags: [String],
         emojiCover: String, matchPercent: Int, mealType: MealType = .other, source: String = "ai_chat",
         ingredients: [RecipeIngredient] = [], steps: [String] = [], deductionItems: [DeductionItem] = [],
         substitutions: [String] = []) {
        self.id = id
        self.name = name
        self.cookTime = cookTime
        self.servings = servings
        self.tags = tags
        self.emojiCover = emojiCover
        self.matchPercent = matchPercent
        self.mealType = mealType
        self.source = source
        self.ingredients = ingredients
        self.steps = steps
        self.deductionItems = deductionItems
        self.substitutions = substitutions
    }
}

extension SavedRecipe {
    /// Convert SuggestedRecipe to SavedRecipe, inferring mealType from tags
    init(from suggested: SuggestedRecipe) {
        let mealType = Self.inferMealType(from: suggested)
        self.init(
            id: suggested.id,
            name: suggested.name,
            cookTime: suggested.cookTime,
            servings: 2,
            tags: suggested.tags,
            emojiCover: suggested.emojiCover,
            matchPercent: suggested.matchPercent,
            mealType: mealType,
            source: suggested.source,
            ingredients: suggested.ingredients,
            steps: suggested.steps,
            deductionItems: suggested.deductionItems,
            substitutions: suggested.substitutions
        )
    }

    private static func inferMealType(from r: SuggestedRecipe) -> MealType {
        let tags = Set(r.tags.map { $0.lowercased() })
        if tags.contains("breakfast") { return .breakfast }
        if tags.contains("lunch") { return .lunch }
        if tags.contains("dinner") || tags.contains("supper") { return .dinner }
        if tags.contains("snack") || tags.contains("snacks") { return .snacks }
        let name = r.name.lowercased()
        if name.contains("breakfast") || name.contains("pancake") || name.contains("omelette") ||
           name.contains("toast") || name.contains("waffle") || name.contains("eggs") { return .breakfast }
        if name.contains("salad") || name.contains("sandwich") || name.contains("wrap") { return .lunch }
        if name.contains("snack") || name.contains("dip") || name.contains("trail mix") { return .snacks }
        return .dinner
    }

    /// Convert to SuggestedRecipe for cooking flow
    var asSuggestedRecipe: SuggestedRecipe {
        SuggestedRecipe(
            id: id,
            name: name,
            cookTime: cookTime,
            matchPercent: matchPercent,
            emojiCover: emojiCover,
            source: source,
            ingredients: ingredients,
            steps: steps,
            deductionItems: deductionItems,
            substitutions: substitutions,
            tags: tags
        )
    }
}

// MARK: - Mock Data

extension PantryItem {
    static let mockItems: [PantryItem] = [
        // ── Dairy ────────────────────────────────────────────────────────────
        PantryItem(name: "Whole Milk", brand: "Organic Valley", category: .dairy,
                   location: .fridge,
                   units: [PantryUnit(fullness: 0.65, isOpened: true)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 4, to: .now),
                   emojiRepresentation: "🥛", silhouetteSymbol: "drop.fill"),

        PantryItem(name: "Greek Yogurt", brand: "Chobani", category: .dairy,
                   location: .fridge,
                   units: [PantryUnit(fullness: 1.0, isOpened: false),
                           PantryUnit(fullness: 0.5, isOpened: true)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 7, to: .now),
                   emojiRepresentation: "🍶", silhouetteSymbol: "cup.and.saucer.fill"),

        PantryItem(name: "Cheddar Cheese", brand: "Tillamook", category: .dairy,
                   location: .fridge,
                   units: [PantryUnit(fullness: 0.8, isOpened: true)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 14, to: .now),
                   emojiRepresentation: "🧀", silhouetteSymbol: "square.fill"),

        PantryItem(name: "Butter", brand: "Kerrygold", category: .dairy,
                   location: .fridge,
                   units: [PantryUnit(fullness: 0.9, isOpened: true)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 60, to: .now),
                   emojiRepresentation: "🧈", silhouetteSymbol: "square.fill"),

        // ── Meat ─────────────────────────────────────────────────────────────
        PantryItem(name: "Chicken Breast", brand: "Perdue", category: .meat,
                   location: .fridge,
                   units: [PantryUnit(fullness: 1.0, isOpened: false)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 2, to: .now),
                   emojiRepresentation: "🍗", silhouetteSymbol: "flame.fill"),

        PantryItem(name: "Ground Beef", brand: "Grass-fed", category: .meat,
                   location: .freezer,
                   units: [PantryUnit(fullness: 1.0, isOpened: false),
                           PantryUnit(fullness: 1.0, isOpened: false)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 90, to: .now),
                   emojiRepresentation: "🥩", silhouetteSymbol: "cube.fill"),

        // ── Seafood ──────────────────────────────────────────────────────────
        PantryItem(name: "Salmon Fillet", brand: "Wild Catch", category: .seafood,
                   location: .freezer,
                   units: [PantryUnit(fullness: 1.0, isOpened: false)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 60, to: .now),
                   emojiRepresentation: "🐟", silhouetteSymbol: "fish.fill"),

        // ── Bakery ───────────────────────────────────────────────────────────
        PantryItem(name: "Sourdough Bread", brand: "Acme", category: .bakery,
                   location: .shelf,
                   units: [PantryUnit(fullness: 0.4, isOpened: true)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 3, to: .now),
                   emojiRepresentation: "🍞", silhouetteSymbol: "rectangle.fill"),

        // ── Beverages ────────────────────────────────────────────────────────
        PantryItem(name: "Orange Juice", brand: "Tropicana", category: .beverages,
                   location: .fridge,
                   units: [PantryUnit(fullness: 0.75, isOpened: true)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 9, to: .now),
                   emojiRepresentation: "🍊", silhouetteSymbol: "drop.fill"),

        // ── Produce ──────────────────────────────────────────────────────────
        PantryItem(name: "Salad Dressing", brand: "Hidden Valley", category: .produce,
                   location: .fridge,
                   units: [PantryUnit(fullness: 0.6, isOpened: true)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 45, to: .now),
                   emojiRepresentation: "🥗", silhouetteSymbol: "cylinder.fill"),

        // ── Leftovers ────────────────────────────────────────────────────────
        PantryItem(name: "Pasta Leftovers", brand: "Homemade", category: .leftovers,
                   location: .fridge,
                   units: [PantryUnit(fullness: 0.7, isOpened: true)],
                   expiryDate: Calendar.current.date(byAdding: .day, value: 1, to: .now),
                   emojiRepresentation: "🍝", silhouetteSymbol: "bowl.fill"),
    ]
}

extension ScanResult {
    /// Temporary PantryItem for display purposes in scan result rows
    var asDisplayItem: PantryItem {
        PantryItem(
            name: productName, brand: brand, category: category,
            location: location,
            units: [PantryUnit(fullness: fullness, isOpened: false)],
            expiryDate: nil,
            emojiRepresentation: emojiRepresentation,
            silhouetteSymbol: "cube.fill"
        )
    }

    static let mockScanResults: [ScanResult] = [
        ScanResult(productName: "Whole Milk",     brand: "Organic Valley", category: .dairy, location: .fridge,
                   confidence: 0.97, fullness: 1.0, emojiRepresentation: "🥛"),
        ScanResult(productName: "Orange Juice",   brand: "Tropicana",      category: .beverages, location: .fridge,
                   confidence: 0.91, fullness: 1.0, emojiRepresentation: "🍊"),
        ScanResult(productName: "Greek Yogurt",   brand: "Chobani",        category: .dairy, location: .fridge,
                   confidence: 0.88, fullness: 1.0, emojiRepresentation: "🍶"),
        ScanResult(productName: "Cheddar Cheese", brand: "Tillamook",      category: .dairy, location: .fridge,
                   confidence: 0.82, fullness: 0.85, emojiRepresentation: "🧀"),
        ScanResult(productName: "Butter",         brand: "Kerrygold",      category: .dairy, location: .fridge,
                   confidence: 0.79, isSelected: false, fullness: 1.0, emojiRepresentation: "🧈"),
        ScanResult(productName: "Salad Dressing", brand: "Hidden Valley",  category: .produce, location: .fridge,
                   confidence: 0.61, isSelected: false, fullness: 0.6, emojiRepresentation: "🥗"),
        ScanResult(productName: "Condiment Bottle", brand: "Heinz",        category: .produce, location: .fridge,
                   confidence: 0.38, isSelected: false, fullness: 0.7, emojiRepresentation: "🫙"),
    ]
}


extension RecipeMessage {
    static let welcomeMessages: [RecipeMessage] = []

    static let suggestionChips: [String] = [
        "15 min recipes",
        "Easy breakfast",
        "Tomato Soup",
    ]
}

// MARK: - Suggested Recipe (demo flow)
struct SuggestedRecipe: Identifiable, Hashable {
    var id = UUID()
    var name: String
    var cookTime: String
    var matchPercent: Int
    var emojiCover: String
    var imageUrl: String? = nil
    var photographerName: String? = nil
    var photographerUrl: String? = nil
    var difficulty: String = "Easy"
    var rating: Double = 5.0
    var source: String = "ai_chat"
    var ingredients: [RecipeIngredient] = []
    var steps: [String] = []
    var deductionItems: [DeductionItem] = []
    var substitutions: [String] = []
    var tags: [String] = []
}

extension SuggestedRecipe {
    static let demoSalmonRecipe = SuggestedRecipe(
        name: "Pan-Seared Salmon with Herbs",
        cookTime: "25 min",
        matchPercent: 95,
        emojiCover: "🐟",
        imageUrl: "https://images.unsplash.com/photo-1467003909585-2f8a72700288?q=80&w=800&auto=format&fit=crop",
        difficulty: "Medium",
        rating: 4.8,
        tags: ["Seafood & Herbs"]
    )
}

// MARK: - Recipe Ingredient with pantry location
struct RecipeIngredient: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var quantity: String
    var pantryItemId: UUID?  // links to PantryItem for location
    var substitution: String? = nil  // per-ingredient substitution from Gemini (e.g. "Margarine" for Butter)
}

extension RecipeIngredient {
    func location(in items: [PantryItem]) -> PantryLocation? {
        guard let pid = pantryItemId,
              let item = items.first(where: { $0.id == pid }) else { return nil }
        return item.location
    }
}

extension SuggestedRecipe {
    static let demoSalmonIngredients: [RecipeIngredient] = {
        let salmonId = PantryItem.mockItems.first(where: { $0.name == "Salmon Fillet" })?.id
        let butterId = PantryItem.mockItems.first(where: { $0.name == "Butter" })?.id
        let dressingId = PantryItem.mockItems.first(where: { $0.name == "Salad Dressing" })?.id
        return [
            RecipeIngredient(name: "Salmon Fillet", quantity: "1 fillet (6 oz)", pantryItemId: salmonId),
            RecipeIngredient(name: "Butter", quantity: "2 tbsp", pantryItemId: butterId),
            RecipeIngredient(name: "Salad Dressing", quantity: "1 tbsp (for glaze)", pantryItemId: dressingId),
            RecipeIngredient(name: "Lemon juice", quantity: "1 tbsp", pantryItemId: nil),
            RecipeIngredient(name: "Fresh herbs (dill or parsley)", quantity: "2 tbsp chopped", pantryItemId: nil),
            RecipeIngredient(name: "Garlic", quantity: "1 clove minced", pantryItemId: nil),
            RecipeIngredient(name: "Salt & Pepper", quantity: "to taste", pantryItemId: nil),
        ]
    }()

    static let demoSalmonSteps: [String] = [
        "Thaw salmon fillet in fridge if frozen. Pat dry with paper towels.",
        "Season both sides with salt and pepper.",
        "Heat a non-stick pan over medium-high. Add 1 tbsp butter.",
        "Place salmon skin-side up. Cook 4–5 min until golden.",
        "Flip and cook 3–4 min more. Add remaining butter, garlic, and herbs.",
        "Drizzle with lemon juice and salad dressing glaze. Serve immediately.",
    ]
}

// MARK: - Deduction Item (post-cooking pantry deduction)
struct DeductionItem: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var unit: String       // "fillet", "tbsp", "clove", "to taste", "fullness"
    var amount: Double
    var pantryItemId: UUID?
    var isFractionalUnit: Bool  // true for tbsp, etc. where we can do 0.5, 1, 1.5
    /// When set (from meal-log LLM), apply this delta directly to fullness instead of estimating from amount.
    var fullnessDelta: Double? = nil
}

extension DeductionItem {
    var displayQuantity: String {
        if unit == "to taste" { return "to taste" }
        if unit == "fullness" {
            let pct = Int((fullnessDelta ?? -amount) * 100)
            return pct <= 0 ? "−\(abs(pct))%" : "+\(pct)%"
        }
        let unitDisplay = (amount == 1 && unit.hasSuffix("s")) ? String(unit.dropLast()) : unit
        if isFractionalUnit {
            return amount == floor(amount) ? "\(Int(amount)) \(unitDisplay)" : "\(amount) \(unitDisplay)"
        }
        return "\(Int(amount)) \(unitDisplay)"
    }

    /// Step size for +/- controls: 0.5 for tbsp/cup, 1 for slices/clove.
    var stepSize: Double {
        let u = unit.lowercased()
        if u.contains("tbsp") || u.contains("tsp") || u.contains("cup") { return 0.5 }
        return 1
    }
}

extension SuggestedRecipe {
    static let demoSalmonDeductions: [DeductionItem] = {
        let salmonId = PantryItem.mockItems.first(where: { $0.name == "Salmon Fillet" })?.id
        let butterId = PantryItem.mockItems.first(where: { $0.name == "Butter" })?.id
        let dressingId = PantryItem.mockItems.first(where: { $0.name == "Salad Dressing" })?.id
        return [
            DeductionItem(name: "Salmon Fillet", unit: "fillet", amount: 1, pantryItemId: salmonId, isFractionalUnit: false),
            DeductionItem(name: "Butter", unit: "tbsp", amount: 2, pantryItemId: butterId, isFractionalUnit: true),
            DeductionItem(name: "Salad Dressing", unit: "tbsp", amount: 1, pantryItemId: dressingId, isFractionalUnit: true),
            DeductionItem(name: "Lemon juice", unit: "tbsp", amount: 1, pantryItemId: nil, isFractionalUnit: true),
            DeductionItem(name: "Fresh herbs", unit: "tbsp", amount: 2, pantryItemId: nil, isFractionalUnit: true),
            DeductionItem(name: "Garlic", unit: "clove", amount: 1, pantryItemId: nil, isFractionalUnit: false),
        ]
    }()
}
