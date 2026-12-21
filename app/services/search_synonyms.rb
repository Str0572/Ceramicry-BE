# Expands a shopper's search words into equivalent shop words ("plate" also finds "thali" and "dish").
# The word groups live in config/search_synonyms.yml so the owner can extend them without code changes.
module SearchSynonyms
  MAX_ALTERNATES = 6

  def self.groups
    @groups ||= Array(YAML.safe_load_file(Rails.root.join("config/search_synonyms.yml"))["groups"]).map do |group|
      group.map { |w| normalize(w) }.uniq
    end
  end

  def self.reload!
    @groups = nil
  end

  def self.normalize(text)
    text.to_s.downcase.scan(/[\p{L}\p{N}]+/).join(" ")
  end

  # Other phrases that mean the same as the query, never including the query itself.
  def self.alternates(query)
    q = normalize(query)
    return [] if q.blank?

    tokens = q.split
    found = []
    groups.each do |group|
      matched = group.find { |w| w == q } || group.find { |w| tokens.include?(w) }
      next unless matched

      group.each do |other|
        next if other == matched

        found << (q == matched ? other : q.gsub(/\b#{Regexp.escape(matched)}\b/, other))
      end
    end
    (found.uniq - [ q ]).first(MAX_ALTERNATES)
  end
end
