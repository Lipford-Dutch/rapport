// Every controller is imported statically, so all of them are registered before
// the page finishes loading. Loading them on demand through stimulus-loading let a
// click land before its controller was connected. A new controller is added
// here by hand; test/javascript_controllers_test.rb fails when one is missing.
import { application } from "controllers/application"

import AutoSubmitController from "controllers/auto_submit_controller"
import AvatarPreviewController from "controllers/avatar_preview_controller"
import BoardController from "controllers/board_controller"
import BulkSelectController from "controllers/bulk_select_controller"
import ComboboxController from "controllers/combobox_controller"
import CopyController from "controllers/copy_controller"
import DisclosureController from "controllers/disclosure_controller"
import DrawerController from "controllers/drawer_controller"
import DuplicateCheckController from "controllers/duplicate_check_controller"
import FiltersController from "controllers/filters_controller"
import ImportMappingController from "controllers/import_mapping_controller"
import ListFilterController from "controllers/list_filter_controller"
import LocalDatetimeController from "controllers/local_datetime_controller"
import LocalTimeController from "controllers/local_time_controller"
import MenuController from "controllers/menu_controller"
import MergeVariablesController from "controllers/merge_variables_controller"
import PopoverController from "controllers/popover_controller"
import RailController from "controllers/rail_controller"
import RowLinkController from "controllers/row_link_controller"
import SearchController from "controllers/search_controller"
import SettingsNavController from "controllers/settings_nav_controller"
import ShortcutsController from "controllers/shortcuts_controller"
import SubmitOnceController from "controllers/submit_once_controller"
import TemplatePickerController from "controllers/template_picker_controller"
import ThemeController from "controllers/theme_controller"
import TypedConfirmController from "controllers/typed_confirm_controller"

application.register("auto-submit", AutoSubmitController)
application.register("avatar-preview", AvatarPreviewController)
application.register("board", BoardController)
application.register("bulk-select", BulkSelectController)
application.register("combobox", ComboboxController)
application.register("copy", CopyController)
application.register("disclosure", DisclosureController)
application.register("drawer", DrawerController)
application.register("duplicate-check", DuplicateCheckController)
application.register("filters", FiltersController)
application.register("import-mapping", ImportMappingController)
application.register("list-filter", ListFilterController)
application.register("local-datetime", LocalDatetimeController)
application.register("local-time", LocalTimeController)
application.register("menu", MenuController)
application.register("merge-variables", MergeVariablesController)
application.register("popover", PopoverController)
application.register("rail", RailController)
application.register("row-link", RowLinkController)
application.register("search", SearchController)
application.register("settings-nav", SettingsNavController)
application.register("shortcuts", ShortcutsController)
application.register("submit-once", SubmitOnceController)
application.register("template-picker", TemplatePickerController)
application.register("theme", ThemeController)
application.register("typed-confirm", TypedConfirmController)
