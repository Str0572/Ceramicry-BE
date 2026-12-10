# Indian-style amount in words, e.g. 125430.50 -> "Rupees One Lakh Twenty Five Thousand Four Hundred Thirty and Fifty Paise Only".
module AmountInWords
  ONES = %w[Zero One Two Three Four Five Six Seven Eight Nine Ten Eleven Twelve Thirteen Fourteen Fifteen Sixteen Seventeen Eighteen Nineteen].freeze
  TENS = %w[_ _ Twenty Thirty Forty Fifty Sixty Seventy Eighty Ninety].freeze

  module_function

  def inr(amount)
    value = amount.to_d.round(2)
    rupees = value.to_i
    paise = ((value - rupees) * 100).round.to_i
    words = "Rupees #{number(rupees)}"
    words += " and #{number(paise)} Paise" if paise.positive?
    "#{words} Only"
  end

  def number(n)
    return "Zero" if n.zero?

    parts = []
    [ [ 10_000_000, "Crore" ], [ 100_000, "Lakh" ], [ 1000, "Thousand" ], [ 100, "Hundred" ] ].each do |size, name|
      next if n < size

      count = n / size
      parts << "#{size == 10_000_000 ? number(count) : below_hundred(count)} #{name}"
      n %= size
    end
    parts << below_hundred(n) if n.positive?
    parts.join(" ")
  end

  def below_hundred(n)
    return ONES[n] if n < 20

    [ TENS[n / 10], (n % 10).positive? ? ONES[n % 10] : nil ].compact.join(" ")
  end
end
