class BackfillAddressStateCodes < ActiveRecord::Migration[8.0]
  def up
    select_rows("SELECT DISTINCT state FROM addresses WHERE state_code IS NULL").flatten.each do |state|
      code = GstStateCodes.code_for(state)
      next unless code

      execute(ActiveRecord::Base.sanitize_sql([ "UPDATE addresses SET state_code = ? WHERE state = ? AND state_code IS NULL", code, state ]))
    end
  end

  def down; end
end
