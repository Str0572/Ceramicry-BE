# GST state codes (first two digits of a GSTIN) and helpers to normalise state names,
# so "Delhi", "NCT of Delhi" and "New Delhi" are all treated as the same place of supply.
module GstStateCodes
  CODES = {
    "01" => "Jammu and Kashmir",
    "02" => "Himachal Pradesh",
    "03" => "Punjab",
    "04" => "Chandigarh",
    "05" => "Uttarakhand",
    "06" => "Haryana",
    "07" => "Delhi",
    "08" => "Rajasthan",
    "09" => "Uttar Pradesh",
    "10" => "Bihar",
    "11" => "Sikkim",
    "12" => "Arunachal Pradesh",
    "13" => "Nagaland",
    "14" => "Manipur",
    "15" => "Mizoram",
    "16" => "Tripura",
    "17" => "Meghalaya",
    "18" => "Assam",
    "19" => "West Bengal",
    "20" => "Jharkhand",
    "21" => "Odisha",
    "22" => "Chhattisgarh",
    "23" => "Madhya Pradesh",
    "24" => "Gujarat",
    "26" => "Dadra and Nagar Haveli and Daman and Diu",
    "27" => "Maharashtra",
    "29" => "Karnataka",
    "30" => "Goa",
    "31" => "Lakshadweep",
    "32" => "Kerala",
    "33" => "Tamil Nadu",
    "34" => "Puducherry",
    "35" => "Andaman and Nicobar Islands",
    "36" => "Telangana",
    "37" => "Andhra Pradesh",
    "38" => "Ladakh",
    "97" => "Other Territory"
  }.freeze

  ALIASES = {
    "nct of delhi" => "07", "new delhi" => "07", "delhi ncr" => "07",
    "orissa" => "21", "pondicherry" => "34", "uttaranchal" => "05",
    "j&k" => "01", "jammu & kashmir" => "01", "tamilnadu" => "33",
    "andaman & nicobar" => "35", "andaman and nicobar" => "35", "andaman & nicobar islands" => "35",
    "daman and diu" => "26", "daman & diu" => "26", "dadra and nagar haveli" => "26",
    "dadra & nagar haveli" => "26", "dnh and dd" => "26"
  }.freeze

  GSTIN_FORMAT = /\A\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]\z/
  GSTIN_CHARSET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ".freeze

  module_function

  def code_for(state_name)
    key = state_name.to_s.strip.downcase.squeeze(" ")
    return nil if key.blank?

    CODES.find { |_code, name| name.downcase == key }&.first || ALIASES[key]
  end

  def name_for(code)
    CODES[code.to_s]
  end

  def state_names
    CODES.reject { |code, _| code == "97" }.values.sort
  end

  def valid_gstin?(gstin)
    value = gstin.to_s.strip.upcase
    return false unless value.match?(GSTIN_FORMAT)

    gstin_checksum(value[0, 14]) == value[14]
  end

  # Standard GSTIN mod-36 check digit.
  def gstin_checksum(first14)
    sum = first14.chars.each_with_index.sum do |ch, i|
      product = GSTIN_CHARSET.index(ch) * (i.even? ? 1 : 2)
      (product / 36) + (product % 36)
    end
    GSTIN_CHARSET[(36 - (sum % 36)) % 36]
  end
end
