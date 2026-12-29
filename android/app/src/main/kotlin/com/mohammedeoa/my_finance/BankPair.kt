package com.mohammedeoa.my_finance

/**
 * One transfer between the owner's accounts makes the banks send two messages:
 * money out of one account and into the other. Tells when two messages are that
 * one transfer. No Android here, so it can be tried on its own.
 */
object BankPair {
    /** The two messages come this close to each other. */
    const val WINDOW_MS = 10L * 60 * 1000

    /** What a transfer message says; [from]/[to] are the digits it shows of each account. */
    data class Side(val out: Boolean, val halalas: Long, val from: Set<String>, val to: Set<String>, val names: Set<String>)

    private const val MASK = "[*xX×•.\\s]{0,10}"
    private const val DIGITS = "([0-9]{4})(?![0-9])"
    private val fromNo = listOf(
        Regex("(?:من|from)\\s*[:：]?\\s*(?:حساب|account)?\\s*[:：]?\\s*$MASK$DIGITS"),
        Regex("(?:من|from)\\s*[:：]\\s*$MASK([0-9]{3})(?![0-9])"),
    )
    private val toNo = listOf(
        Regex("(?:الي|لحساب|المستفيد|\\bto\\b)\\s*[:：]?\\s*(?:حساب|account)?\\s*[:：]?\\s*$MASK$DIGITS"),
        Regex("(?:الي|لحساب|المستفيد|\\bto\\b)\\s*[:：]\\s*$MASK([0-9]{3})(?![0-9])"),
        Regex("(?:^|\\n)\\s*لـ?\\s*[:：]?\\s*$MASK$DIGITS"),
    )
    private val fromName = listOf(
        Regex("(?:من|المرسل|from)\\s*[:：]\\s*([^0-9\\n;*][^\\n;]*)"),
        Regex("(?:من|المرسل|from)\\s*[:：]?\\s*[0-9*x]{3,}\\s*;\\s*([^0-9\\n;*][^\\n;]*)"),
    )
    private val toName = listOf(
        Regex("(?:الي|المستفيد|\\bto\\b)\\s*[:：]\\s*([^0-9\\n;*][^\\n;]*)"),
        Regex("(?:الي|المستفيد|\\bto\\b)\\s*[:：]?\\s*[0-9*x]{3,}\\s*;\\s*([^0-9\\n;*][^\\n;]*)"),
    )
    private const val CUR = "(?:sar|sr|ر\\.?\\s?س\\.?|ريال)"
    private const val NUM = "([0-9][0-9,]*(?:\\.[0-9]+)?)"
    private val sums = listOf(
        Regex("(?:مبلغ|amount)\\s*[:：]?\\s*$CUR?\\s*$NUM"),
        Regex("$CUR\\s*$NUM"),
        Regex("$NUM\\s*$CUR"),
    )
    private val bankWords = listOf("بنك", "مصرف", "bank")

    private fun fold(raw: String): String {
        val b = StringBuilder()
        for (c in raw.lowercase()) {
            when (c) {
                in '٠'..'٩' -> b.append('0' + (c - '٠'))
                '٫' -> b.append('.')
                '٬' -> b.append(',')
                'أ', 'إ', 'آ' -> b.append('ا')
                'ة' -> b.append('ه')
                'ى' -> b.append('ي')
                '\r' -> {}
                else -> b.append(c)
            }
        }
        return b.toString()
    }

    /** Null when [body] is not a transfer in or out. */
    fun read(body: String): Side? {
        val t = fold(body)
        val head = t.split("\n").filter { it.isNotBlank() }.take(2).joinToString(" ")
        val transfer = listOf("حوال", "تحويل", "transfer").any { head.contains(it) }
        val incoming = listOf("وارد", "ايداع", "incoming", "received", "deposit").any { head.contains(it) }
        val outgoing = listOf("صادر", "خصم", "outgoing", "sent", "debit").any { head.contains(it) }
        if (incoming == outgoing || (outgoing && !transfer)) return null
        val sum = sums.firstNotNullOfOrNull { r ->
            r.find(t)?.groupValues?.get(1)?.replace(",", "")?.toBigDecimalOrNull()?.takeIf { it.signum() > 0 }
        } ?: return null
        fun all(list: List<Regex>) = list.flatMap { r -> r.findAll(t).map { it.groupValues[1].trim() } }.toSet()
        // A full name only: one word, or a bank's name, may be anyone's.
        val names = all(if (outgoing) toName else fromName)
            .map { it.replace(Regex("[^a-z\\u0621-\\u064a ]"), " ").replace(Regex("\\s+"), " ").trim() }
            .filter { n -> n.contains(' ') && bankWords.none { n.contains(it) } }.toSet()
        return Side(outgoing, sum.movePointRight(2).toLong(), all(fromNo), all(toNo), names)
    }

    private fun meet(a: Set<String>, b: Set<String>) = a.any { x -> b.any { y -> x.endsWith(y) || y.endsWith(x) } }

    /**
     * The same money leaving one account and reaching the other: the same amount and
     * the same account on one side. With no account to compare on a side, the same full
     * name does. Only an equal amount is not enough: money received may be paid on at once.
     */
    fun same(a: Side, b: Side): Boolean {
        if (a.out == b.out || a.halalas != b.halalas) return false
        if (meet(a.from, b.from) || meet(a.to, b.to)) return true
        val differ = (a.from.isNotEmpty() && b.from.isNotEmpty()) || (a.to.isNotEmpty() && b.to.isNotEmpty())
        return !differ && a.names.any { it in b.names }
    }
}
