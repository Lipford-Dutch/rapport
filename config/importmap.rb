# Pin npm packages by running ./bin/importmap

pin "application"
pin "confirm"
pin "double_press"
pin "frame_loads"
pin "signed_in"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin_all_from "app/javascript/controllers", under: "controllers"
