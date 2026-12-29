import Foundation

// Recipes describe read-only investigations. Only registered diagnostics can be invoked.
struct DiagnosticRecipe: Codable, Equatable, Identifiable {
    let id:String
    let version:Int
    let name:String
    let englishName:String
    let summary:String
    let englishSummary:String
    let keywords:[String]
    let tools:[Diagnostic]
    let guidance:String

    var valid:Bool {
        let allowed=Set(Diagnostic.allCases).subtracting([.directory])
        return id.range(of:"^[a-z][a-z0-9_-]{0,47}$",options:.regularExpression) != nil &&
            version>0 && !name.isEmpty && name.count<=60 && !englishName.isEmpty && englishName.count<=80 &&
            !summary.isEmpty && summary.count<=800 && !englishSummary.isEmpty && englishSummary.count<=800 &&
            !keywords.isEmpty && keywords.count<=40 && keywords.allSatisfy{!$0.isEmpty && $0.count<=80} &&
            !tools.isEmpty && Set(tools).count==tools.count && Set(tools).isSubset(of:allowed) &&
            !guidance.isEmpty && guidance.count<=4000
    }

    // A selected recipe defines the investigation scope even for a generic question.
    static func scope(_ available:Set<Diagnostic>, recipe:Self?, hasNamedDirectory:Bool=false) -> Set<Diagnostic> {
        guard let recipe,recipe.valid else{return available}
        var allowed=Set(recipe.tools)
        if recipe.tools.contains(.disk) && hasNamedDirectory {allowed.insert(.directory)}
        return available.intersection(allowed)
    }

    static func match(_ question:String, in recipes:[Self])->Self? {
        let q=question.lowercased()
        let scores=recipes.map { recipe in
            (recipe, recipe.keywords.filter { q.contains($0.lowercased()) }.reduce(0){$0+$1.count})
        }.filter{$0.1>0}.sorted{$0.1>$1.1}
        guard let first=scores.first, scores.count==1 || first.1>scores[1].1 else{return nil}
        return first.0
    }

    static func command(_ question:String, in recipes:[Self])->(recipe:Self?, question:String)? {
        guard question.hasPrefix("/") else{return nil}
        let parts=question.dropFirst().split(maxSplits:1,whereSeparator:{$0.isWhitespace})
        guard let command=parts.first else{return (nil,"")}
        let recipe=recipes.first{$0.id==String(command).lowercased()}
        return (recipe,parts.count>1 ? String(parts[1]) : "")
    }
}


// Store a snapshot so historical consultations retain the selected recipe's identity.
struct RecipeReference:Codable,Equatable {
    let id:String
    let name:String
    let englishName:String
    let version:Int
    init(_ recipe:DiagnosticRecipe) {
        id=recipe.id;name=recipe.name;englishName=recipe.englishName;version=recipe.version
    }
}
