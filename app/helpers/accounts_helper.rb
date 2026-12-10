module AccountsHelper
  # "Firefox on Linux" from a user agent, close enough to recognise a browser by.
  def browser_label(user_agent)
    agent = user_agent.to_s
    browser = case agent
    when /Edg(e|A|iOS)?\// then "Edge"
    when /OPR\// then "Opera"
    when /Firefox\/|FxiOS\// then "Firefox"
    when /Chrom(e|ium)\/|CriOS\// then "Chrome"
    when /Safari\// then "Safari"
    end
    system = case agent
    when /iPhone|iPad/ then "iOS"
    when /Android/ then "Android"
    when /Windows/ then "Windows"
    when /Macintosh/ then "macOS"
    when /Linux|CrOS/ then "Linux"
    end
    return "Unknown browser" unless browser || system

    [ browser || "Browser", system ].compact.join(" on ")
  end
end
