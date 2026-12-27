import Foundation

/// One question of mathematics as a person types or says it, and its answer, checked by hand and by a separate program before anything was run.
struct MathTask {
    let id: String, topic: String, text: String, french: Bool, fresh: Bool
    /// One group for every thing the answer must hold, each with the ways to write it. A proof has none: it is read by a person.
    let want: [[String]]
    var proof = false
}

/// 40 questions from school to hard, a third in French, and 20 more that nobody looks at until the end.
enum MathSuite {
    static let all = first + fresh
    static func named(_ id: String) -> MathTask? { all.first { $0.id == id } }
    private static func t(_ id: String, _ topic: String, _ text: String, _ want: [[String]], fr: Bool = false, fresh: Bool = false, proof: Bool = false) -> MathTask { MathTask(id: id, topic: topic, text: text, french: fr, fresh: fresh, want: want, proof: proof) }
    static let first = [
        t("times", "sums", "what is 48 times 17", [["816"]]),
        t("fractions", "fractions", "3/4 + 5/6", [["19/12", "1 7/12", "1.58"]]),
        t("percent-of", "percent", "combien font 15 % de 240", [["36"]], fr: true),
        t("brackets", "sums", "what is (12 + 8) * 3 - 4^2", [["44"]]),
        t("roots-powers", "sums", "square root of 144 plus 5 squared", [["37"]]),
        t("root-50", "sums", "racine carrée de 50", [["5√2", "7.07"]], fr: true),
        t("jacket", "percent", "a jacket costs 80 dollars and is reduced by 35 percent, what is the new price", [["52"]]),
        t("what-percent", "percent", "30 is what percent of 120", [["25"]]),
        t("hours", "units", "convertis 3,5 heures en minutes", [["210"]], fr: true),
        t("two-64", "sums", "2 to the power of 64", [["18446744073709551616"]]),
        t("quadratic", "equations", "x squared plus three x equals ten", [["2"], ["-5"]]),
        t("linear", "equations", "résous 3x - 7 = 2x + 5", [["12"]], fr: true),
        t("quadratic-surd", "equations", "solve 2x^2 - 4x - 1 = 0", [["√6", "2.22"], ["±", "-0.22", "-√6"]]),
        t("no-real", "equations", "x² + x + 1 = 0", [["aucune", "pas de solution", "complexe", "i√3"]], fr: true),
        t("system-2", "systems", "solve 2x + 3y = 12 and x - y = 1", [["x=3"], ["y=2"]]),
        t("system-3", "systems", "résous le système x + y + z = 6, 2x - y + z = 3, x + 2y - z = 2", [["x=1"], ["y=2"], ["z=3"]], fr: true),
        t("primes", "numbers", "factor 360 into primes", [["2^3", "2³", "2×2×2"], ["3^2", "3²", "3×3"], ["5"]]),
        t("gcd", "numbers", "greatest common divisor of 252 and 198", [["18"]]),
        t("spread", "statistics", "mean, median and standard deviation of 4, 8, 6, 5, 3, 7", [["5.5"], ["1.71", "1.708", "1.7078", "1.87"]]),
        t("heron", "geometry", "area of a triangle with sides 13, 14 and 15", [["84"]]),
        t("circle", "geometry", "aire d'un cercle de rayon 7 cm", [["49π", "153.9"]], fr: true),
        t("ladder", "geometry", "A ladder 10 m long leans against a wall with its foot 6 m from the wall. How high does it reach?", [["8"]]),
        t("d-product", "derivatives", "derivative of x^3 ln(x)", [["3x²ln", "x²(3ln", "x²(1+3ln", "x²+3x²ln"]]),
        t("d-quotient", "derivatives", "dérivée de sin(x)/x", [["xcos(x)-sin(x)", "xcosx-sinx", "cos(x)/x-sin(x)/x²"]], fr: true),
        t("by-parts", "integrals", "integral of x e^x from 0 to 1", [["1"]]),
        t("log-area", "integrals", "calcule l'intégrale de ln(x) entre 1 et e", [["1"]], fr: true),
        t("quartic", "integrals", "find the integral of 1/(1+x^4) from 0 to infinity", [["π/(2√2)", "π√2/4", "√2π/4", "1.11"]]),
        t("limit", "functions", "limit of (1 - cos x)/x^2 as x goes to 0", [["1/2", "0.5", "½"]]),
        t("extremes", "functions", "what are the maximum and minimum of x^3 - 3x + 1 on the interval from -2 to 3", [["19"], ["-1"]]),
        t("how-many", "functions", "how many real solutions does the equation e^x = 3x have", [["2", "two"]]),
        t("dice", "probability", "I roll two fair dice. What is the probability that the sum is at least 9?", [["5/18", "10/36", "27.8", "0.278"]]),
        t("urn", "probability", "Une urne contient 5 boules rouges et 3 bleues. On tire 3 boules sans remise. Quelle est la probabilité d'obtenir exactement 2 rouges ?", [["15/28", "53.6", "53.57", "0.536"]], fr: true),
        t("bayes", "probability", "A test is 99% sensitive and 95% specific. 1% of people have the disease. Someone tests positive. What is the probability they have it?", [["1/6", "16.7", "16.67", "0.167"]]),
        t("banana", "counting", "How many different 5 letter words can be made from the letters of BANANA?", [["60"]]),
        t("trains", "word problems", "Two trains 300 km apart drive towards each other at 70 km/h and 80 km/h. After how long do they meet?", [["2", "two"]]),
        t("ages", "word problems", "Un père a 40 ans et son fils 10 ans. Dans combien d'années le père aura-t-il deux fois l'âge de son fils ?", [["20"]], fr: true),
        t("square-n", "hard", "Find all integers n such that n^2 + 19n + 92 is a perfect square", [["-8"], ["-11"]]),
        t("remainder", "hard", "What is the remainder when 7^2024 is divided by 100?", [["1", "01"]]),
        t("root-2", "proofs", "Démontre que la racine carrée de 2 est irrationnelle", [], fr: true, proof: true),
        t("odd-sum", "proofs", "Prove that the sum of the first n odd numbers is n squared", [], proof: true),
    ]
    static let fresh = [
        t("f-fractions", "fractions", "7/8 minus 1/3", [["13/24", "0.54"]], fresh: true),
        t("f-increase", "percent", "augmente 250 de 12 %", [["280"]], fr: true, fresh: true),
        t("f-linear", "equations", "five x minus eight equals two x plus thirteen", [["7"]], fresh: true),
        t("f-quadratic", "equations", "x au carré moins cinq x plus six égale zéro", [["2"], ["3"]], fr: true, fresh: true),
        t("f-surd", "equations", "solve x^2 = 2x + 7", [["2√2", "3.83", "√8"], ["±", "-1.83", "-2√2"]], fresh: true),
        t("f-system", "systems", "résous 3x + 2y = 7 et 5x - y = 3", [["x=1"], ["y=2"]], fr: true, fresh: true),
        t("f-lcm", "numbers", "least common multiple of 84 and 120", [["840"]], fresh: true),
        t("f-sphere", "geometry", "volume d'une sphère de rayon 3", [["36π", "113.1", "113.097"]], fr: true, fresh: true),
        t("f-d-poly", "derivatives", "derivative of x^4 - 2x^2 + 7", [["4x³-4x", "4x(x²-1)"]], fresh: true),
        t("f-d-root", "derivatives", "derivative of sqrt(1 + x^2)", [["x/√(1+x²)", "x/√(x²+1)"]], fresh: true),
        t("f-parts", "integrals", "intégrale de x² sin(x) entre 0 et pi", [["π²-4", "5.87"]], fr: true, fresh: true),
        t("f-trig", "equations", "solve cos(2x) = sin(x) for x between 0 and 2 pi", [["π/6"], ["5π/6"], ["3π/2"]], fresh: true),
        t("f-limit", "functions", "limit of sqrt(x^2 + x) - x as x goes to infinity", [["1/2", "0.5", "½"]], fresh: true),
        t("f-marbles", "probability", "A bag has 4 red, 5 green and 6 blue marbles. Two are drawn without replacement. What is the probability that they have different colours?", [["74/105", "70.5", "0.705"]], fresh: true),
        t("f-coins", "probability", "On lance une pièce 10 fois. Quelle est la probabilité d'obtenir au moins 8 faces ?", [["7/128", "56/1024", "5.47", "5.5", "0.0547"]], fr: true, fresh: true),
        t("f-pipes", "word problems", "A tank fills in 6 hours with one pipe and in 4 hours with another. How long does it take with both open?", [["2.4", "12/5", "2h24", "2hours24", "2hoursand24", "24min"]], fresh: true),
        t("f-divisors", "numbers", "How many positive divisors does 5040 have?", [["60"]], fresh: true),
        t("f-rectangle", "word problems", "Un rectangle a un périmètre de 34 cm et une aire de 60 cm². Quelles sont ses dimensions ?", [["12"], ["5"]], fr: true, fresh: true),
        t("f-square-sum", "hard", "Find the sum of all positive integers n for which n^2 + 12n - 2007 is a perfect square", [["1464"]], fresh: true),
        t("f-six", "proofs", "Prove that n^3 - n is divisible by 6 for every integer n", [], fresh: true, proof: true),
    ]
}
