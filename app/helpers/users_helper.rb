module UsersHelper
  # What an owner loses by becoming a member: every page and action behind
  # require_owner, and a say over other people's tokens, entries and views.
  def demote_confirmation(user)
    lost = "manage users, workspace settings, packs, webhooks or connected apps, erase records, " \
      "or change other people's timeline entries, shared views and tokens"
    if user == current_user
      "Step down as an owner? You will no longer be able to #{lost}. Only another owner can make you an owner again."
    else
      "Make #{user.name} a member? They will no longer be able to #{lost}. An owner can make them an owner again."
    end
  end
end
