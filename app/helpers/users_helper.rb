module UsersHelper
  # What an owner loses by becoming a member: every page and action behind
  # require_owner, and what Activity#deletable_by?, SavedView#manageable_by?
  # and ApiTokensController allow owners with other people's things.
  def demote_confirmation(user)
    lost = "manage users, workspace settings, packs, webhooks or connected apps, erase records, " \
      "delete other people's timeline entries, change or delete other people's shared views, or revoke other people's tokens"
    if user == current_user
      "Step down as an owner? You will no longer be able to #{lost}. In the app, only another owner can make you an owner again."
    else
      "Make #{user.name} a member? They will no longer be able to #{lost}. An owner can make them an owner again."
    end
  end

  def reset_password_confirmation(user)
    if user.active?
      "Reset #{user.name}'s password? They are signed out everywhere and need the new password to sign in. Their API tokens keep working."
    else
      "Reset #{user.name}'s password? They still cannot sign in until you reactivate them."
    end
  end
end
