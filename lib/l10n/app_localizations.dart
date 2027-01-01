import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of S
/// returned by `S.of(context)`.
///
/// Applications need to include `S.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: S.localizationsDelegates,
///   supportedLocales: S.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the S.supportedLocales
/// property.
abstract class S {
  S(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static S of(BuildContext context) {
    return Localizations.of<S>(context, S)!;
  }

  static const LocalizationsDelegate<S> delegate = _SDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
    Locale('zh'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Iroru'**
  String get appTitle;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get navSearch;

  /// No description provided for @navMy.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get navMy;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @feedSettings.
  ///
  /// In en, this message translates to:
  /// **'Feed settings'**
  String get feedSettings;

  /// No description provided for @searchOnlineWorks.
  ///
  /// In en, this message translates to:
  /// **'Search online works'**
  String get searchOnlineWorks;

  /// No description provided for @layout.
  ///
  /// In en, this message translates to:
  /// **'Layout'**
  String get layout;

  /// No description provided for @layoutBigGrid.
  ///
  /// In en, this message translates to:
  /// **'Large grid'**
  String get layoutBigGrid;

  /// No description provided for @layoutSmallGrid.
  ///
  /// In en, this message translates to:
  /// **'Small grid'**
  String get layoutSmallGrid;

  /// No description provided for @layoutList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get layoutList;

  /// No description provided for @subtitleFilter.
  ///
  /// In en, this message translates to:
  /// **'Subtitle filter'**
  String get subtitleFilter;

  /// No description provided for @offlineModeMessage.
  ///
  /// In en, this message translates to:
  /// **'Offline mode: Network connection failed, only downloaded content is accessible'**
  String get offlineModeMessage;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @searchTypeKeyword.
  ///
  /// In en, this message translates to:
  /// **'Keyword'**
  String get searchTypeKeyword;

  /// No description provided for @searchTypeTag.
  ///
  /// In en, this message translates to:
  /// **'Tag'**
  String get searchTypeTag;

  /// No description provided for @searchTypeVa.
  ///
  /// In en, this message translates to:
  /// **'Voice Actor'**
  String get searchTypeVa;

  /// No description provided for @searchTypeCircle.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get searchTypeCircle;

  /// No description provided for @searchTypeRjNumber.
  ///
  /// In en, this message translates to:
  /// **'RJ Number'**
  String get searchTypeRjNumber;

  /// No description provided for @searchHintKeyword.
  ///
  /// In en, this message translates to:
  /// **'Enter work name or keyword...'**
  String get searchHintKeyword;

  /// No description provided for @searchHintTag.
  ///
  /// In en, this message translates to:
  /// **'Enter tag name...'**
  String get searchHintTag;

  /// No description provided for @searchHintVa.
  ///
  /// In en, this message translates to:
  /// **'Enter voice actor name...'**
  String get searchHintVa;

  /// No description provided for @searchHintCircle.
  ///
  /// In en, this message translates to:
  /// **'Enter circle name...'**
  String get searchHintCircle;

  /// No description provided for @searchHintRjNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter number...'**
  String get searchHintRjNumber;

  /// No description provided for @ageRatingAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get ageRatingAll;

  /// No description provided for @ageRatingGeneral.
  ///
  /// In en, this message translates to:
  /// **'All Ages'**
  String get ageRatingGeneral;

  /// No description provided for @ageRatingR15.
  ///
  /// In en, this message translates to:
  /// **'R-15'**
  String get ageRatingR15;

  /// No description provided for @ageRatingAdult.
  ///
  /// In en, this message translates to:
  /// **'Adult'**
  String get ageRatingAdult;

  /// No description provided for @salesRangeAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get salesRangeAll;

  /// No description provided for @sortRelease.
  ///
  /// In en, this message translates to:
  /// **'Release Date'**
  String get sortRelease;

  /// No description provided for @sortCreateAt.
  ///
  /// In en, this message translates to:
  /// **'Added Date'**
  String get sortCreateAt;

  /// No description provided for @sortCreateDate.
  ///
  /// In en, this message translates to:
  /// **'Catalog Date'**
  String get sortCreateDate;

  /// No description provided for @sortRating.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get sortRating;

  /// No description provided for @sortReviewCount.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get sortReviewCount;

  /// No description provided for @sortRandom.
  ///
  /// In en, this message translates to:
  /// **'Random'**
  String get sortRandom;

  /// No description provided for @sortDlCount.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get sortDlCount;

  /// No description provided for @sortPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get sortPrice;

  /// No description provided for @sortNsfw.
  ///
  /// In en, this message translates to:
  /// **'All Ages'**
  String get sortNsfw;

  /// No description provided for @sortUpdatedAt.
  ///
  /// In en, this message translates to:
  /// **'Marked Date'**
  String get sortUpdatedAt;

  /// No description provided for @sortAsc.
  ///
  /// In en, this message translates to:
  /// **'Ascending'**
  String get sortAsc;

  /// No description provided for @sortDesc.
  ///
  /// In en, this message translates to:
  /// **'Descending'**
  String get sortDesc;

  /// No description provided for @sortOptions.
  ///
  /// In en, this message translates to:
  /// **'Sort Options'**
  String get sortOptions;

  /// No description provided for @sortField.
  ///
  /// In en, this message translates to:
  /// **'Sort Field'**
  String get sortField;

  /// No description provided for @sortDirection.
  ///
  /// In en, this message translates to:
  /// **'Sort Direction'**
  String get sortDirection;

  /// No description provided for @displayModeAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get displayModeAll;

  /// No description provided for @displayModePopular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get displayModePopular;

  /// No description provided for @displayModeRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get displayModeRecommended;

  /// No description provided for @jpAsmrSortTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get jpAsmrSortTitle;

  /// No description provided for @jpAsmrPopularPeriod.
  ///
  /// In en, this message translates to:
  /// **'Popularity Period'**
  String get jpAsmrPopularPeriod;

  /// No description provided for @jpAsmrCommentsPeriod.
  ///
  /// In en, this message translates to:
  /// **'Comment Period'**
  String get jpAsmrCommentsPeriod;

  /// No description provided for @jpAsmrPeriodRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get jpAsmrPeriodRecent;

  /// No description provided for @jpAsmrPeriodWeek.
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get jpAsmrPeriodWeek;

  /// No description provided for @jpAsmrPeriodTwoWeeks.
  ///
  /// In en, this message translates to:
  /// **'Two Weeks'**
  String get jpAsmrPeriodTwoWeeks;

  /// No description provided for @jpAsmrPeriodMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get jpAsmrPeriodMonth;

  /// No description provided for @jpAsmrPeriodSixMonths.
  ///
  /// In en, this message translates to:
  /// **'Six Months'**
  String get jpAsmrPeriodSixMonths;

  /// No description provided for @jpAsmrPeriodYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get jpAsmrPeriodYear;

  /// No description provided for @jpAsmrPeriodAllTime.
  ///
  /// In en, this message translates to:
  /// **'All Time'**
  String get jpAsmrPeriodAllTime;

  /// No description provided for @jpAsmrPeriodSelectYear.
  ///
  /// In en, this message translates to:
  /// **'Select Year'**
  String get jpAsmrPeriodSelectYear;

  /// No description provided for @jpAsmrPeriodSelectMonth.
  ///
  /// In en, this message translates to:
  /// **'Select Year and Month'**
  String get jpAsmrPeriodSelectMonth;

  /// Year selected for the Japanese ASMR archive
  ///
  /// In en, this message translates to:
  /// **'{year}'**
  String jpAsmrArchiveYear(int year);

  /// Year and month selected for the Japanese ASMR archive
  ///
  /// In en, this message translates to:
  /// **'{year}-{month}'**
  String jpAsmrArchiveMonth(int year, String month);

  /// No description provided for @subtitlePriorityHighest.
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get subtitlePriorityHighest;

  /// No description provided for @subtitlePriorityLowest.
  ///
  /// In en, this message translates to:
  /// **'Deferred'**
  String get subtitlePriorityLowest;

  /// No description provided for @translationSourceGoogle.
  ///
  /// In en, this message translates to:
  /// **'Google Translate'**
  String get translationSourceGoogle;

  /// No description provided for @translationSourceYoudao.
  ///
  /// In en, this message translates to:
  /// **'Youdao Translate'**
  String get translationSourceYoudao;

  /// No description provided for @translationSourceMicrosoft.
  ///
  /// In en, this message translates to:
  /// **'Microsoft Translate'**
  String get translationSourceMicrosoft;

  /// No description provided for @translationSourceLlm.
  ///
  /// In en, this message translates to:
  /// **'LLM Translate'**
  String get translationSourceLlm;

  /// No description provided for @progressMarked.
  ///
  /// In en, this message translates to:
  /// **'Marked'**
  String get progressMarked;

  /// No description provided for @progressListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get progressListening;

  /// No description provided for @progressListened.
  ///
  /// In en, this message translates to:
  /// **'Listened'**
  String get progressListened;

  /// No description provided for @progressReplay.
  ///
  /// In en, this message translates to:
  /// **'Replay'**
  String get progressReplay;

  /// No description provided for @progressPostponed.
  ///
  /// In en, this message translates to:
  /// **'Postponed'**
  String get progressPostponed;

  /// No description provided for @loginTitle.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get loginTitle;

  /// No description provided for @register.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get register;

  /// No description provided for @addAccount.
  ///
  /// In en, this message translates to:
  /// **'Add Account'**
  String get addAccount;

  /// No description provided for @registerAccount.
  ///
  /// In en, this message translates to:
  /// **'Register Account'**
  String get registerAccount;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @serverAddress.
  ///
  /// In en, this message translates to:
  /// **'Server Address'**
  String get serverAddress;

  /// No description provided for @serverCookie.
  ///
  /// In en, this message translates to:
  /// **'Server Cookie'**
  String get serverCookie;

  /// No description provided for @login.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get login;

  /// No description provided for @loginSuccess.
  ///
  /// In en, this message translates to:
  /// **'Login successful'**
  String get loginSuccess;

  /// No description provided for @loginFailed.
  ///
  /// In en, this message translates to:
  /// **'Login failed'**
  String get loginFailed;

  /// No description provided for @registerFailed.
  ///
  /// In en, this message translates to:
  /// **'Registration failed'**
  String get registerFailed;

  /// No description provided for @usernameMinLength.
  ///
  /// In en, this message translates to:
  /// **'Username must be at least 5 characters'**
  String get usernameMinLength;

  /// No description provided for @passwordMinLength.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 5 characters'**
  String get passwordMinLength;

  /// No description provided for @accountAdded.
  ///
  /// In en, this message translates to:
  /// **'Account \"{username}\" has been added'**
  String accountAdded(String username);

  /// No description provided for @testConnection.
  ///
  /// In en, this message translates to:
  /// **'Test Connection'**
  String get testConnection;

  /// No description provided for @testing.
  ///
  /// In en, this message translates to:
  /// **'Testing...'**
  String get testing;

  /// No description provided for @enterServerAddressToTest.
  ///
  /// In en, this message translates to:
  /// **'Please enter server address to test connection'**
  String get enterServerAddressToTest;

  /// No description provided for @latencyMs.
  ///
  /// In en, this message translates to:
  /// **'{ms}ms'**
  String latencyMs(String ms);

  /// No description provided for @connectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Connection failed'**
  String get connectionFailed;

  /// No description provided for @guestModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Guest Mode Confirmation'**
  String get guestModeTitle;

  /// No description provided for @guestModeMessage.
  ///
  /// In en, this message translates to:
  /// **'Guest mode has limited functionality:\n\n• Cannot mark or rate works\n• Cannot create playlists\n• Cannot sync progress\n\nGuest mode uses a demo account to connect to the server, which may be unstable.'**
  String get guestModeMessage;

  /// No description provided for @continueGuestMode.
  ///
  /// In en, this message translates to:
  /// **'Continue with Guest Mode'**
  String get continueGuestMode;

  /// No description provided for @guestAccountAdded.
  ///
  /// In en, this message translates to:
  /// **'Guest account has been added'**
  String get guestAccountAdded;

  /// No description provided for @guestLoginFailed.
  ///
  /// In en, this message translates to:
  /// **'Guest login failed'**
  String get guestLoginFailed;

  /// No description provided for @guestMode.
  ///
  /// In en, this message translates to:
  /// **'Guest Mode'**
  String get guestMode;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @filter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get filter;

  /// No description provided for @advancedFilter.
  ///
  /// In en, this message translates to:
  /// **'Advanced Filter'**
  String get advancedFilter;

  /// No description provided for @enterSearchContent.
  ///
  /// In en, this message translates to:
  /// **'Please enter search content'**
  String get enterSearchContent;

  /// No description provided for @searchTag.
  ///
  /// In en, this message translates to:
  /// **'Search tags...'**
  String get searchTag;

  /// No description provided for @minRating.
  ///
  /// In en, this message translates to:
  /// **'Min Rating'**
  String get minRating;

  /// No description provided for @minRatingStars.
  ///
  /// In en, this message translates to:
  /// **'{stars} stars'**
  String minRatingStars(String stars);

  /// No description provided for @searchHistory.
  ///
  /// In en, this message translates to:
  /// **'Search History'**
  String get searchHistory;

  /// Shown while previous search results remain visible during an update.
  ///
  /// In en, this message translates to:
  /// **'Updating search results…'**
  String get searchUpdating;

  /// Explains that visible results are from the previous search after an update failed.
  ///
  /// In en, this message translates to:
  /// **'Update failed. Showing previous search results.'**
  String get searchUpdateFailedShowingPrevious;

  /// Labels old video search history that did not record its original scope.
  ///
  /// In en, this message translates to:
  /// **'Older searches (scope unknown)'**
  String get searchLegacyHistory;

  /// Warns that search history storage is unavailable and new entries are temporary.
  ///
  /// In en, this message translates to:
  /// **'Search history cannot be saved. New entries remain only until the app closes.'**
  String get searchHistoryNotSaved;

  /// Confirmation when clearing search history for the current scope and source.
  ///
  /// In en, this message translates to:
  /// **'Clear search history for this scope?'**
  String get clearCurrentSearchHistoryConfirm;

  /// No description provided for @clearSearchHistory.
  ///
  /// In en, this message translates to:
  /// **'Clear Search History'**
  String get clearSearchHistory;

  /// No description provided for @clearSearchHistoryConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to clear all search history?'**
  String get clearSearchHistoryConfirm;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @searchHistoryCleared.
  ///
  /// In en, this message translates to:
  /// **'Search history cleared'**
  String get searchHistoryCleared;

  /// No description provided for @noSearchHistory.
  ///
  /// In en, this message translates to:
  /// **'No search history'**
  String get noSearchHistory;

  /// No description provided for @excludeMode.
  ///
  /// In en, this message translates to:
  /// **'Exclude'**
  String get excludeMode;

  /// No description provided for @includeMode.
  ///
  /// In en, this message translates to:
  /// **'Include'**
  String get includeMode;

  /// No description provided for @includeModeTapAgainHint.
  ///
  /// In en, this message translates to:
  /// **'Include: {searchType} (tap again to switch to exclude mode)'**
  String includeModeTapAgainHint(String searchType);

  /// No description provided for @noResults.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get noResults;

  /// No description provided for @loadFailed.
  ///
  /// In en, this message translates to:
  /// **'Load failed'**
  String get loadFailed;

  /// No description provided for @loadFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Load failed: {error}'**
  String loadFailedWithError(String error);

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get loading;

  /// No description provided for @calculating.
  ///
  /// In en, this message translates to:
  /// **'Calculating...'**
  String get calculating;

  /// No description provided for @getFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to retrieve'**
  String get getFailed;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @accountManagement.
  ///
  /// In en, this message translates to:
  /// **'Account Management'**
  String get accountManagement;

  /// No description provided for @accountManagementSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Multi-account management, switch accounts'**
  String get accountManagementSubtitle;

  /// No description provided for @privacyMode.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode'**
  String get privacyMode;

  /// No description provided for @privacyModeEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled - Playback info is hidden'**
  String get privacyModeEnabled;

  /// No description provided for @privacyModeDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get privacyModeDisabled;

  /// No description provided for @permissionManagement.
  ///
  /// In en, this message translates to:
  /// **'Permission Management'**
  String get permissionManagement;

  /// No description provided for @permissionManagementSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Notification permissions, background running permissions'**
  String get permissionManagementSubtitle;

  /// No description provided for @desktopFloatingLyric.
  ///
  /// In en, this message translates to:
  /// **'Desktop Floating Lyrics'**
  String get desktopFloatingLyric;

  /// No description provided for @floatingLyricEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled - Lyrics will display on desktop'**
  String get floatingLyricEnabled;

  /// No description provided for @floatingLyricDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get floatingLyricDisabled;

  /// No description provided for @floatingLyricTouch.
  ///
  /// In en, this message translates to:
  /// **'Floating Lyric Lock'**
  String get floatingLyricTouch;

  /// No description provided for @floatingLyricTouchEnabled.
  ///
  /// In en, this message translates to:
  /// **'Unlocked - Drag floating lyrics, long press to lock'**
  String get floatingLyricTouchEnabled;

  /// No description provided for @floatingLyricTouchDisabled.
  ///
  /// In en, this message translates to:
  /// **'Locked - Long press floating lyrics to unlock'**
  String get floatingLyricTouchDisabled;

  /// No description provided for @floatingLyricClickThrough.
  ///
  /// In en, this message translates to:
  /// **'Floating Lyric Click-Through'**
  String get floatingLyricClickThrough;

  /// No description provided for @floatingLyricClickThroughEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled - Floating lyrics ignore mouse input'**
  String get floatingLyricClickThroughEnabled;

  /// No description provided for @floatingLyricClickThroughDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled - Floating lyrics can be dragged'**
  String get floatingLyricClickThroughDisabled;

  /// No description provided for @floatingFPS.
  ///
  /// In en, this message translates to:
  /// **'Show FPS'**
  String get floatingFPS;

  /// No description provided for @floatingFPSEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled - FPS shown at bottom-left of floating window'**
  String get floatingFPSEnabled;

  /// No description provided for @floatingFPSDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get floatingFPSDisabled;

  /// No description provided for @floatingNetworkSpeed.
  ///
  /// In en, this message translates to:
  /// **'Show Network Speed'**
  String get floatingNetworkSpeed;

  /// No description provided for @floatingNetworkSpeedEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled - Speed shown at bottom-right of floating window'**
  String get floatingNetworkSpeedEnabled;

  /// No description provided for @floatingNetworkSpeedDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get floatingNetworkSpeedDisabled;

  /// No description provided for @styleSettings.
  ///
  /// In en, this message translates to:
  /// **'Style Settings'**
  String get styleSettings;

  /// No description provided for @styleSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Customize font, color, transparency, etc.'**
  String get styleSettingsSubtitle;

  /// No description provided for @downloadPath.
  ///
  /// In en, this message translates to:
  /// **'Download Path'**
  String get downloadPath;

  /// No description provided for @downloadPathSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Set the download location for audio, comics, and videos'**
  String get downloadPathSubtitle;

  /// No description provided for @maxConcurrentDownloads.
  ///
  /// In en, this message translates to:
  /// **'Max Concurrent Downloads'**
  String get maxConcurrentDownloads;

  /// No description provided for @maxConcurrentDownloadsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Limit simultaneous download tasks'**
  String get maxConcurrentDownloadsSubtitle;

  /// No description provided for @cacheManagement.
  ///
  /// In en, this message translates to:
  /// **'Cache Management'**
  String get cacheManagement;

  /// No description provided for @currentCache.
  ///
  /// In en, this message translates to:
  /// **'Current cache: {size}'**
  String currentCache(String size);

  /// No description provided for @themeSettings.
  ///
  /// In en, this message translates to:
  /// **'Theme Settings'**
  String get themeSettings;

  /// No description provided for @themeSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Dark mode, theme color, etc.'**
  String get themeSettingsSubtitle;

  /// No description provided for @uiSettings.
  ///
  /// In en, this message translates to:
  /// **'UI Settings'**
  String get uiSettings;

  /// No description provided for @uiSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Player, detail page, cards, etc.'**
  String get uiSettingsSubtitle;

  /// No description provided for @preferenceSettings.
  ///
  /// In en, this message translates to:
  /// **'Preference Settings'**
  String get preferenceSettings;

  /// No description provided for @preferenceSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Translation, playback, and network'**
  String get preferenceSettingsSubtitle;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTitle;

  /// No description provided for @unknownVersion.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get unknownVersion;

  /// No description provided for @licenseLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load LICENSE file'**
  String get licenseLoadFailed;

  /// No description provided for @licenseEmpty.
  ///
  /// In en, this message translates to:
  /// **'LICENSE content is empty'**
  String get licenseEmpty;

  /// No description provided for @failedToLoadAbout.
  ///
  /// In en, this message translates to:
  /// **'Failed to load about info'**
  String get failedToLoadAbout;

  /// No description provided for @newVersionFound.
  ///
  /// In en, this message translates to:
  /// **'New Version Found'**
  String get newVersionFound;

  /// No description provided for @newVersionAvailable.
  ///
  /// In en, this message translates to:
  /// **'{version} available (current: {current})'**
  String newVersionAvailable(String version, String current);

  /// No description provided for @versionInfo.
  ///
  /// In en, this message translates to:
  /// **'Version Info'**
  String get versionInfo;

  /// No description provided for @currentVersion.
  ///
  /// In en, this message translates to:
  /// **'Current version: {version}'**
  String currentVersion(String version);

  /// No description provided for @checkUpdate.
  ///
  /// In en, this message translates to:
  /// **'Check for Updates'**
  String get checkUpdate;

  /// Setting that selects the release channel used for update checks.
  ///
  /// In en, this message translates to:
  /// **'Update Channel'**
  String get updateChannel;

  /// The stable release channel.
  ///
  /// In en, this message translates to:
  /// **'Stable'**
  String get stableUpdateChannel;

  /// The Android beta prerelease channel.
  ///
  /// In en, this message translates to:
  /// **'Beta'**
  String get betaUpdateChannel;

  /// Explains why beta updates are disabled on non-Android platforms.
  ///
  /// In en, this message translates to:
  /// **'Beta is available only on Android.'**
  String get betaOnlyAndroid;

  /// Shown after a successful check finds no published beta release.
  ///
  /// In en, this message translates to:
  /// **'No beta release is available yet.'**
  String get noBetaRelease;

  /// No description provided for @author.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get author;

  /// No description provided for @projectRepo.
  ///
  /// In en, this message translates to:
  /// **'Project Repository'**
  String get projectRepo;

  /// No description provided for @upstreamAuthor.
  ///
  /// In en, this message translates to:
  /// **'Upstream Author'**
  String get upstreamAuthor;

  /// No description provided for @upstreamRepo.
  ///
  /// In en, this message translates to:
  /// **'Upstream Repository'**
  String get upstreamRepo;

  /// No description provided for @openSourceLicense.
  ///
  /// In en, this message translates to:
  /// **'Open Source License'**
  String get openSourceLicense;

  /// No description provided for @cannotOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Cannot open link'**
  String get cannotOpenLink;

  /// No description provided for @openLinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to open link: {error}'**
  String openLinkFailed(String error);

  /// No description provided for @foundNewVersion.
  ///
  /// In en, this message translates to:
  /// **'Found new version {version}'**
  String foundNewVersion(String version);

  /// No description provided for @view.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get view;

  /// No description provided for @noNewerVersion.
  ///
  /// In en, this message translates to:
  /// **'No newer version in this channel'**
  String get noNewerVersion;

  /// No description provided for @checkUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Update check failed, please check network connection'**
  String get checkUpdateFailed;

  /// No description provided for @onlineMarks.
  ///
  /// In en, this message translates to:
  /// **'Online Marks'**
  String get onlineMarks;

  /// No description provided for @historyRecord.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyRecord;

  /// No description provided for @playlists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get playlists;

  /// No description provided for @downloaded.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get downloaded;

  /// No description provided for @downloadTasks.
  ///
  /// In en, this message translates to:
  /// **'Download Tasks'**
  String get downloadTasks;

  /// No description provided for @subtitleLibrary.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Library'**
  String get subtitleLibrary;

  /// No description provided for @all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @marked.
  ///
  /// In en, this message translates to:
  /// **'Marked'**
  String get marked;

  /// No description provided for @listening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get listening;

  /// No description provided for @listened.
  ///
  /// In en, this message translates to:
  /// **'Listened'**
  String get listened;

  /// No description provided for @replayMark.
  ///
  /// In en, this message translates to:
  /// **'Replay'**
  String get replayMark;

  /// No description provided for @postponed.
  ///
  /// In en, this message translates to:
  /// **'Postponed'**
  String get postponed;

  /// No description provided for @switchToSmallGrid.
  ///
  /// In en, this message translates to:
  /// **'Switch to small grid view'**
  String get switchToSmallGrid;

  /// No description provided for @switchToList.
  ///
  /// In en, this message translates to:
  /// **'Switch to list view'**
  String get switchToList;

  /// No description provided for @switchToLargeGrid.
  ///
  /// In en, this message translates to:
  /// **'Switch to large grid view'**
  String get switchToLargeGrid;

  /// No description provided for @sort.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get sort;

  /// No description provided for @noPlayHistory.
  ///
  /// In en, this message translates to:
  /// **'No play history'**
  String get noPlayHistory;

  /// No description provided for @clearHistory.
  ///
  /// In en, this message translates to:
  /// **'Clear History'**
  String get clearHistory;

  /// No description provided for @clearHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear History'**
  String get clearHistoryTitle;

  /// No description provided for @clearHistoryConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to clear all play history? This action cannot be undone.'**
  String get clearHistoryConfirm;

  /// No description provided for @popularNoSort.
  ///
  /// In en, this message translates to:
  /// **'Popular mode does not support sorting'**
  String get popularNoSort;

  /// No description provided for @recommendedNoSort.
  ///
  /// In en, this message translates to:
  /// **'Recommended mode does not support sorting'**
  String get recommendedNoSort;

  /// No description provided for @showAllWorks.
  ///
  /// In en, this message translates to:
  /// **'Show all works'**
  String get showAllWorks;

  /// No description provided for @showOnlySubtitled.
  ///
  /// In en, this message translates to:
  /// **'Show only subtitled works'**
  String get showOnlySubtitled;

  /// No description provided for @selectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String selectedCount(int count);

  /// No description provided for @selectAll.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get selectAll;

  /// No description provided for @deselectAll.
  ///
  /// In en, this message translates to:
  /// **'Deselect All'**
  String get deselectAll;

  /// No description provided for @select.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get select;

  /// No description provided for @noDownloadTasks.
  ///
  /// In en, this message translates to:
  /// **'No download tasks'**
  String get noDownloadTasks;

  /// No description provided for @nFiles.
  ///
  /// In en, this message translates to:
  /// **'{count} files'**
  String nFiles(int count);

  /// No description provided for @errorWithMessage.
  ///
  /// In en, this message translates to:
  /// **'Error: {error}'**
  String errorWithMessage(String error);

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @resume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get resume;

  /// No description provided for @deletionConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm Delete'**
  String get deletionConfirmTitle;

  /// No description provided for @deletionConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {count} selected download tasks? Downloaded files will also be removed.'**
  String deletionConfirmMessage(int count);

  /// No description provided for @deletedNFiles.
  ///
  /// In en, this message translates to:
  /// **'Deleted {count} files'**
  String deletedNFiles(int count);

  /// No description provided for @downloadStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get downloadStatusPending;

  /// No description provided for @downloadStatusDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get downloadStatusDownloading;

  /// No description provided for @downloadStatusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get downloadStatusCompleted;

  /// No description provided for @downloadStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get downloadStatusFailed;

  /// No description provided for @downloadStatusPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get downloadStatusPaused;

  /// No description provided for @translationFailed.
  ///
  /// In en, this message translates to:
  /// **'Translation failed: {error}'**
  String translationFailed(String error);

  /// No description provided for @copiedToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied {label}: {text}'**
  String copiedToClipboard(String label, String text);

  /// No description provided for @loadingFileList.
  ///
  /// In en, this message translates to:
  /// **'Loading file list...'**
  String get loadingFileList;

  /// No description provided for @loadFileListFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load file list: {error}'**
  String loadFileListFailed(String error);

  /// No description provided for @playlistTitle.
  ///
  /// In en, this message translates to:
  /// **'Playback Queue'**
  String get playlistTitle;

  /// No description provided for @playbackQueueHistory.
  ///
  /// In en, this message translates to:
  /// **'Playback queue history'**
  String get playbackQueueHistory;

  /// Indicates the current page in the playback queue browser.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String queueBrowserPagePosition(int current, int total);

  /// No description provided for @clearPlaybackQueueTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear playback queue?'**
  String get clearPlaybackQueueTitle;

  /// No description provided for @clearPlaybackQueueMessage.
  ///
  /// In en, this message translates to:
  /// **'This will stop playback and remove every item from the queue.'**
  String get clearPlaybackQueueMessage;

  /// Confirmation before deleting the historical playback queue being viewed.
  ///
  /// In en, this message translates to:
  /// **'Clear this historical playback queue?'**
  String get clearHistoricalPlaybackQueueMessage;

  /// No description provided for @noAudioPlaying.
  ///
  /// In en, this message translates to:
  /// **'No audio playing'**
  String get noAudioPlaying;

  /// No description provided for @playbackSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback Speed'**
  String get playbackSpeed;

  /// No description provided for @backward10s.
  ///
  /// In en, this message translates to:
  /// **'Backward 10s'**
  String get backward10s;

  /// No description provided for @forward10s.
  ///
  /// In en, this message translates to:
  /// **'Forward 10s'**
  String get forward10s;

  /// No description provided for @sleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep Timer'**
  String get sleepTimer;

  /// No description provided for @repeatMode.
  ///
  /// In en, this message translates to:
  /// **'Repeat Mode'**
  String get repeatMode;

  /// No description provided for @repeatOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get repeatOff;

  /// No description provided for @repeatOne.
  ///
  /// In en, this message translates to:
  /// **'Single'**
  String get repeatOne;

  /// No description provided for @repeatAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get repeatAll;

  /// No description provided for @repeatSequentialQueuePlayback.
  ///
  /// In en, this message translates to:
  /// **'Sequential Queue Playback'**
  String get repeatSequentialQueuePlayback;

  /// No description provided for @repeatSingleTrackPlayback.
  ///
  /// In en, this message translates to:
  /// **'Single Track Repeat'**
  String get repeatSingleTrackPlayback;

  /// No description provided for @repeatQueuePlayback.
  ///
  /// In en, this message translates to:
  /// **'Queue Repeat'**
  String get repeatQueuePlayback;

  /// No description provided for @addMark.
  ///
  /// In en, this message translates to:
  /// **'Add Mark'**
  String get addMark;

  /// No description provided for @viewDetail.
  ///
  /// In en, this message translates to:
  /// **'View Detail'**
  String get viewDetail;

  /// No description provided for @volume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get volume;

  /// No description provided for @sleepTimerTitle.
  ///
  /// In en, this message translates to:
  /// **'Sleep Timer'**
  String get sleepTimerTitle;

  /// No description provided for @aboutToStop.
  ///
  /// In en, this message translates to:
  /// **'About to stop'**
  String get aboutToStop;

  /// No description provided for @remainingTime.
  ///
  /// In en, this message translates to:
  /// **'Remaining time'**
  String get remainingTime;

  /// No description provided for @finishCurrentTrack.
  ///
  /// In en, this message translates to:
  /// **'Stop after current track finishes'**
  String get finishCurrentTrack;

  /// No description provided for @addMinutes.
  ///
  /// In en, this message translates to:
  /// **'+{min} min'**
  String addMinutes(int min);

  /// No description provided for @cancelTimer.
  ///
  /// In en, this message translates to:
  /// **'Cancel Timer'**
  String get cancelTimer;

  /// No description provided for @duration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get duration;

  /// No description provided for @specifyTime.
  ///
  /// In en, this message translates to:
  /// **'Specify Time'**
  String get specifyTime;

  /// No description provided for @selectTimerDuration.
  ///
  /// In en, this message translates to:
  /// **'Select timer duration'**
  String get selectTimerDuration;

  /// No description provided for @selectStopTime.
  ///
  /// In en, this message translates to:
  /// **'Select the time to stop playback'**
  String get selectStopTime;

  /// No description provided for @markWork.
  ///
  /// In en, this message translates to:
  /// **'Mark Work'**
  String get markWork;

  /// No description provided for @addToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to Playlist'**
  String get addToPlaylist;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @createPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Create Playlist'**
  String get createPlaylist;

  /// No description provided for @addPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add Playlist'**
  String get addPlaylist;

  /// No description provided for @playlistName.
  ///
  /// In en, this message translates to:
  /// **'Playlist Name'**
  String get playlistName;

  /// No description provided for @enterPlaylistName.
  ///
  /// In en, this message translates to:
  /// **'Enter name'**
  String get enterPlaylistName;

  /// No description provided for @privacySetting.
  ///
  /// In en, this message translates to:
  /// **'Privacy Setting'**
  String get privacySetting;

  /// No description provided for @playlistDescription.
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get playlistDescription;

  /// No description provided for @addDescription.
  ///
  /// In en, this message translates to:
  /// **'Add a description'**
  String get addDescription;

  /// No description provided for @enterPlaylistNameWarning.
  ///
  /// In en, this message translates to:
  /// **'Please enter a playlist name'**
  String get enterPlaylistNameWarning;

  /// No description provided for @enterPlaylistLink.
  ///
  /// In en, this message translates to:
  /// **'Please enter a playlist link'**
  String get enterPlaylistLink;

  /// No description provided for @switchAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Switch Account'**
  String get switchAccountTitle;

  /// No description provided for @switchAccountConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to switch to account \"{username}\"?'**
  String switchAccountConfirm(String username);

  /// No description provided for @switchedToAccount.
  ///
  /// In en, this message translates to:
  /// **'Switched to account: {username}'**
  String switchedToAccount(String username);

  /// No description provided for @switchFailed.
  ///
  /// In en, this message translates to:
  /// **'Switch failed, please check account info'**
  String get switchFailed;

  /// No description provided for @switchFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Switch failed: {error}'**
  String switchFailedWithError(String error);

  /// No description provided for @noAccounts.
  ///
  /// In en, this message translates to:
  /// **'No accounts'**
  String get noAccounts;

  /// No description provided for @tapToAddAccount.
  ///
  /// In en, this message translates to:
  /// **'Tap the button in the bottom right to add an account'**
  String get tapToAddAccount;

  /// No description provided for @currentAccount.
  ///
  /// In en, this message translates to:
  /// **'Current Account'**
  String get currentAccount;

  /// No description provided for @switchAction.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get switchAction;

  /// No description provided for @deleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete Account'**
  String get deleteAccount;

  /// No description provided for @deleteAccountConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete account \"{username}\"? This action cannot be undone.'**
  String deleteAccountConfirm(String username);

  /// No description provided for @accountDeleted.
  ///
  /// In en, this message translates to:
  /// **'Account deleted'**
  String get accountDeleted;

  /// No description provided for @deletionFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Deletion failed: {error}'**
  String deletionFailedWithError(String error);

  /// No description provided for @subtitleLibraryPriority.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Library Priority'**
  String get subtitleLibraryPriority;

  /// No description provided for @selectSubtitlePriority.
  ///
  /// In en, this message translates to:
  /// **'Select subtitle library priority for auto-loading:'**
  String get selectSubtitlePriority;

  /// No description provided for @subtitlePriorityHighestDesc.
  ///
  /// In en, this message translates to:
  /// **'Search subtitle library first, then online/downloads'**
  String get subtitlePriorityHighestDesc;

  /// No description provided for @subtitlePriorityLowestDesc.
  ///
  /// In en, this message translates to:
  /// **'Search online/downloads first, then subtitle library'**
  String get subtitlePriorityLowestDesc;

  /// Preference for automatically opening text preview search with the last keyword.
  ///
  /// In en, this message translates to:
  /// **'Automatically search the last keyword'**
  String get autoSearchLastSubtitleQuery;

  /// Explains when text preview search opens automatically.
  ///
  /// In en, this message translates to:
  /// **'Search for the last keyword when opening a text preview.'**
  String get autoSearchLastSubtitleQueryDesc;

  /// No description provided for @translationSourceSettings.
  ///
  /// In en, this message translates to:
  /// **'Translation Source Settings'**
  String get translationSourceSettings;

  /// No description provided for @selectTranslationProvider.
  ///
  /// In en, this message translates to:
  /// **'Select translation service provider:'**
  String get selectTranslationProvider;

  /// No description provided for @translationTargetLanguage.
  ///
  /// In en, this message translates to:
  /// **'Target Language'**
  String get translationTargetLanguage;

  /// No description provided for @autoSaveTranslatedLyrics.
  ///
  /// In en, this message translates to:
  /// **'Automatically save translated lyrics'**
  String get autoSaveTranslatedLyrics;

  /// No description provided for @autoSaveTranslatedLyricsDesc.
  ///
  /// In en, this message translates to:
  /// **'Save translations to the subtitle library; otherwise show them temporarily.'**
  String get autoSaveTranslatedLyricsDesc;

  /// Audio preference for translating work detail content automatically.
  ///
  /// In en, this message translates to:
  /// **'Automatic translation'**
  String get autoTranslateWorkDetails;

  /// Explains what the automatic work detail translation preference translates.
  ///
  /// In en, this message translates to:
  /// **'Translate the work title, visible resources and subtitle previews automatically'**
  String get autoTranslateWorkDetailsDesc;

  /// No description provided for @selectTranslationTargetLanguage.
  ///
  /// In en, this message translates to:
  /// **'Select target language:'**
  String get selectTranslationTargetLanguage;

  /// No description provided for @translationLanguageFollowApp.
  ///
  /// In en, this message translates to:
  /// **'Follow App Language'**
  String get translationLanguageFollowApp;

  /// No description provided for @translationLanguageZhHans.
  ///
  /// In en, this message translates to:
  /// **'Simplified Chinese'**
  String get translationLanguageZhHans;

  /// No description provided for @translationLanguageZhHant.
  ///
  /// In en, this message translates to:
  /// **'Traditional Chinese'**
  String get translationLanguageZhHant;

  /// No description provided for @translationLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get translationLanguageEnglish;

  /// No description provided for @translationLanguageJapanese.
  ///
  /// In en, this message translates to:
  /// **'Japanese'**
  String get translationLanguageJapanese;

  /// No description provided for @needsConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Needs configuration'**
  String get needsConfiguration;

  /// No description provided for @llmTranslation.
  ///
  /// In en, this message translates to:
  /// **'LLM Translation'**
  String get llmTranslation;

  /// No description provided for @goToConfigure.
  ///
  /// In en, this message translates to:
  /// **'Configure'**
  String get goToConfigure;

  /// No description provided for @subtitlePrioritySettingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Subtitle library priority'**
  String get subtitlePrioritySettingSubtitle;

  /// No description provided for @generalTranslation.
  ///
  /// In en, this message translates to:
  /// **'General translation'**
  String get generalTranslation;

  /// No description provided for @subtitleTranslation.
  ///
  /// In en, this message translates to:
  /// **'Subtitle translation'**
  String get subtitleTranslation;

  /// No description provided for @translationSource.
  ///
  /// In en, this message translates to:
  /// **'Translation Source'**
  String get translationSource;

  /// No description provided for @llmSettings.
  ///
  /// In en, this message translates to:
  /// **'LLM Settings'**
  String get llmSettings;

  /// No description provided for @llmSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'API URL, key, and model'**
  String get llmSettingsSubtitle;

  /// No description provided for @audioFormatPreference.
  ///
  /// In en, this message translates to:
  /// **'Audio Preferences'**
  String get audioFormatPreference;

  /// No description provided for @audioFormatSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Default subtitle, format, and sound preferences'**
  String get audioFormatSubtitle;

  /// No description provided for @audioTapPlaylistMode.
  ///
  /// In en, this message translates to:
  /// **'Audio Add Mode'**
  String get audioTapPlaylistMode;

  /// No description provided for @selectAudioTapPlaylistMode.
  ///
  /// In en, this message translates to:
  /// **'Choose how tapping audio updates the playback queue:'**
  String get selectAudioTapPlaylistMode;

  /// No description provided for @audioTapPlaylistModeReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace Playback Queue'**
  String get audioTapPlaylistModeReplace;

  /// No description provided for @audioTapPlaylistModeReplaceDescription.
  ///
  /// In en, this message translates to:
  /// **'Replace the current playback queue with every playable audio file in the tapped file\'s folder.'**
  String get audioTapPlaylistModeReplaceDescription;

  /// No description provided for @audioTapPlaylistModeAppendDirectory.
  ///
  /// In en, this message translates to:
  /// **'Play Next'**
  String get audioTapPlaylistModeAppendDirectory;

  /// No description provided for @audioTapPlaylistModeAppendDirectoryDescription.
  ///
  /// In en, this message translates to:
  /// **'Place the tapped audio after the current track without interrupting playback.'**
  String get audioTapPlaylistModeAppendDirectoryDescription;

  /// No description provided for @audioTapPlaylistModeAppendSingle.
  ///
  /// In en, this message translates to:
  /// **'Add to Playback Queue'**
  String get audioTapPlaylistModeAppendSingle;

  /// No description provided for @audioTapPlaylistModeAppendSingleDescription.
  ///
  /// In en, this message translates to:
  /// **'Add the tapped audio to the end of the playback queue without interrupting or switching playback.'**
  String get audioTapPlaylistModeAppendSingleDescription;

  /// No description provided for @audioTapPlaylistModeAppendChip.
  ///
  /// In en, this message translates to:
  /// **'Play Next'**
  String get audioTapPlaylistModeAppendChip;

  /// No description provided for @audioTapPlaylistModeAppendSingleChip.
  ///
  /// In en, this message translates to:
  /// **'Add to Playback Queue'**
  String get audioTapPlaylistModeAppendSingleChip;

  /// No description provided for @copyName.
  ///
  /// In en, this message translates to:
  /// **'Copy Name'**
  String get copyName;

  /// No description provided for @preloadNextTitle.
  ///
  /// In en, this message translates to:
  /// **'Preload Next Track'**
  String get preloadNextTitle;

  /// No description provided for @preloadNextSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Preload the next track to cache before the current one ends to avoid playback gaps'**
  String get preloadNextSubtitle;

  /// No description provided for @selectPreloadThreshold.
  ///
  /// In en, this message translates to:
  /// **'Preload starts when remaining time of the current track is below this threshold:'**
  String get selectPreloadThreshold;

  /// No description provided for @preloadOptionOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get preloadOptionOff;

  /// No description provided for @preloadOptionSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds} seconds'**
  String preloadOptionSeconds(int seconds);

  /// No description provided for @preloadOptionCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get preloadOptionCustom;

  /// No description provided for @preloadCustomInputTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom Preload Threshold'**
  String get preloadCustomInputTitle;

  /// No description provided for @preloadCustomInputHint.
  ///
  /// In en, this message translates to:
  /// **'Seconds (1-300)'**
  String get preloadCustomInputHint;

  /// No description provided for @preloadCustomInputRangeError.
  ///
  /// In en, this message translates to:
  /// **'Please enter a number between 1 and 300'**
  String get preloadCustomInputRangeError;

  /// No description provided for @preloadCustomValueLabel.
  ///
  /// In en, this message translates to:
  /// **'{value} s'**
  String preloadCustomValueLabel(int value);

  /// No description provided for @keepScreenAwake.
  ///
  /// In en, this message translates to:
  /// **'Keep Screen Awake'**
  String get keepScreenAwake;

  /// No description provided for @keepScreenAwakeDesc.
  ///
  /// In en, this message translates to:
  /// **'Keep the screen on during playback'**
  String get keepScreenAwakeDesc;

  /// No description provided for @audioHaptics.
  ///
  /// In en, this message translates to:
  /// **'Audio Haptics (Beta)'**
  String get audioHaptics;

  /// No description provided for @audioHapticsDesc.
  ///
  /// In en, this message translates to:
  /// **'Vibrate with downloaded audio while the app is foregrounded'**
  String get audioHapticsDesc;

  /// No description provided for @audioHapticsIntensity.
  ///
  /// In en, this message translates to:
  /// **'Intensity'**
  String get audioHapticsIntensity;

  /// No description provided for @audioGain.
  ///
  /// In en, this message translates to:
  /// **'Global Audio Gain'**
  String get audioGain;

  /// No description provided for @audioGainDesc.
  ///
  /// In en, this message translates to:
  /// **'0 dB is original audio; excessive boost may distort or damage hearing'**
  String get audioGainDesc;

  /// No description provided for @audioGainAttenuationDesc.
  ///
  /// In en, this message translates to:
  /// **'Reduce all audio; 0 dB keeps the original level'**
  String get audioGainAttenuationDesc;

  /// No description provided for @audioGainPassthroughDesc.
  ///
  /// In en, this message translates to:
  /// **'Unavailable while audio passthrough is on'**
  String get audioGainPassthroughDesc;

  /// No description provided for @block.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get block;

  /// No description provided for @blockingSettings.
  ///
  /// In en, this message translates to:
  /// **'Blocking Settings'**
  String get blockingSettings;

  /// No description provided for @blockingSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Blocked tags, voice actors, and circles'**
  String get blockingSettingsSubtitle;

  /// No description provided for @audioPassthrough.
  ///
  /// In en, this message translates to:
  /// **'Audio Passthrough (Beta)'**
  String get audioPassthrough;

  /// No description provided for @audioPassthroughDescWindows.
  ///
  /// In en, this message translates to:
  /// **'Use WASAPI exclusive output (restart required)'**
  String get audioPassthroughDescWindows;

  /// No description provided for @audioPassthroughDescMac.
  ///
  /// In en, this message translates to:
  /// **'Use CoreAudio exclusive output'**
  String get audioPassthroughDescMac;

  /// No description provided for @audioPassthroughDisableDesc.
  ///
  /// In en, this message translates to:
  /// **'Disable audio passthrough mode'**
  String get audioPassthroughDisableDesc;

  /// No description provided for @warning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get warning;

  /// No description provided for @audioPassthroughWarning.
  ///
  /// In en, this message translates to:
  /// **'This feature is not fully tested and may cause unexpected audio output. Are you sure you want to enable it?'**
  String get audioPassthroughWarning;

  /// No description provided for @exclusiveModeEnabled.
  ///
  /// In en, this message translates to:
  /// **'Exclusive mode enabled (restart required)'**
  String get exclusiveModeEnabled;

  /// No description provided for @audioPassthroughEnabled.
  ///
  /// In en, this message translates to:
  /// **'Audio passthrough mode enabled'**
  String get audioPassthroughEnabled;

  /// No description provided for @audioPassthroughDisabled.
  ///
  /// In en, this message translates to:
  /// **'Audio passthrough mode disabled'**
  String get audioPassthroughDisabled;

  /// No description provided for @tagVoteSupport.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get tagVoteSupport;

  /// No description provided for @tagVoteOppose.
  ///
  /// In en, this message translates to:
  /// **'Oppose'**
  String get tagVoteOppose;

  /// No description provided for @tagVoted.
  ///
  /// In en, this message translates to:
  /// **'Voted'**
  String get tagVoted;

  /// No description provided for @votedSupport.
  ///
  /// In en, this message translates to:
  /// **'Voted support'**
  String get votedSupport;

  /// No description provided for @votedOppose.
  ///
  /// In en, this message translates to:
  /// **'Voted oppose'**
  String get votedOppose;

  /// No description provided for @voteCancelled.
  ///
  /// In en, this message translates to:
  /// **'Vote cancelled'**
  String get voteCancelled;

  /// No description provided for @voteFailed.
  ///
  /// In en, this message translates to:
  /// **'Vote failed: {error}'**
  String voteFailed(String error);

  /// No description provided for @blockThisTag.
  ///
  /// In en, this message translates to:
  /// **'Block this tag'**
  String get blockThisTag;

  /// No description provided for @copyTag.
  ///
  /// In en, this message translates to:
  /// **'Copy Tag'**
  String get copyTag;

  /// No description provided for @addTag.
  ///
  /// In en, this message translates to:
  /// **'Add Tag'**
  String get addTag;

  /// No description provided for @loadTagsFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load tags: {error}'**
  String loadTagsFailed(String error);

  /// No description provided for @selectAtLeastOneTag.
  ///
  /// In en, this message translates to:
  /// **'Please select at least one tag'**
  String get selectAtLeastOneTag;

  /// No description provided for @tagSubmitSuccess.
  ///
  /// In en, this message translates to:
  /// **'Tags submitted successfully, awaiting server processing'**
  String get tagSubmitSuccess;

  /// No description provided for @bindEmailFirst.
  ///
  /// In en, this message translates to:
  /// **'Please go to www.asmr.one to bind your email first'**
  String get bindEmailFirst;

  /// No description provided for @selectedNTags.
  ///
  /// In en, this message translates to:
  /// **'Selected {count} tags:'**
  String selectedNTags(int count);

  /// No description provided for @noMatchingTags.
  ///
  /// In en, this message translates to:
  /// **'No matching tags found'**
  String get noMatchingTags;

  /// No description provided for @loadFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Load failed, tap to retry'**
  String get loadFailedRetry;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @playlistPrivacyPrivate.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get playlistPrivacyPrivate;

  /// No description provided for @playlistPrivacyUnlisted.
  ///
  /// In en, this message translates to:
  /// **'Unlisted'**
  String get playlistPrivacyUnlisted;

  /// No description provided for @playlistPrivacyPublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get playlistPrivacyPublic;

  /// No description provided for @systemPlaylistMarked.
  ///
  /// In en, this message translates to:
  /// **'My Marked'**
  String get systemPlaylistMarked;

  /// No description provided for @systemPlaylistLiked.
  ///
  /// In en, this message translates to:
  /// **'My Liked'**
  String get systemPlaylistLiked;

  /// No description provided for @totalNWorks.
  ///
  /// In en, this message translates to:
  /// **'{count} works'**
  String totalNWorks(int count);

  /// No description provided for @pageNOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Page {current} / {total}'**
  String pageNOfTotal(int current, int total);

  /// No description provided for @translateTitle.
  ///
  /// In en, this message translates to:
  /// **'Translate'**
  String get translateTitle;

  /// No description provided for @translateDescription.
  ///
  /// In en, this message translates to:
  /// **'Translate Description'**
  String get translateDescription;

  /// No description provided for @translating.
  ///
  /// In en, this message translates to:
  /// **'Translating...'**
  String get translating;

  /// No description provided for @translationFallbackNotice.
  ///
  /// In en, this message translates to:
  /// **'Translation failed, auto-switched to {source}'**
  String translationFallbackNotice(String source);

  /// No description provided for @tagLabel.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get tagLabel;

  /// No description provided for @vaLabel.
  ///
  /// In en, this message translates to:
  /// **'Voice Actors'**
  String get vaLabel;

  /// No description provided for @circleLabel.
  ///
  /// In en, this message translates to:
  /// **'Circle'**
  String get circleLabel;

  /// No description provided for @releaseDate.
  ///
  /// In en, this message translates to:
  /// **'Release Date'**
  String get releaseDate;

  /// No description provided for @ratingLabel.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get ratingLabel;

  /// No description provided for @salesLabel.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get salesLabel;

  /// No description provided for @priceLabel.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get priceLabel;

  /// No description provided for @durationLabel.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get durationLabel;

  /// No description provided for @ageRatingLabel.
  ///
  /// In en, this message translates to:
  /// **'Age Rating'**
  String get ageRatingLabel;

  /// No description provided for @hasSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Has Subtitle'**
  String get hasSubtitle;

  /// No description provided for @noSubtitle.
  ///
  /// In en, this message translates to:
  /// **'No Subtitle'**
  String get noSubtitle;

  /// No description provided for @description.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get description;

  /// No description provided for @fileList.
  ///
  /// In en, this message translates to:
  /// **'File List'**
  String get fileList;

  /// No description provided for @series.
  ///
  /// In en, this message translates to:
  /// **'Series'**
  String get series;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Switch display language'**
  String get settingsLanguageSubtitle;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow System'**
  String get languageSystem;

  /// No description provided for @languageZh.
  ///
  /// In en, this message translates to:
  /// **'简体中文'**
  String get languageZh;

  /// No description provided for @languageZhTw.
  ///
  /// In en, this message translates to:
  /// **'繁體中文'**
  String get languageZhTw;

  /// No description provided for @languageEn.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEn;

  /// No description provided for @languageJa.
  ///
  /// In en, this message translates to:
  /// **'日本語'**
  String get languageJa;

  /// No description provided for @themeModeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark Mode'**
  String get themeModeDark;

  /// No description provided for @themeModeLight.
  ///
  /// In en, this message translates to:
  /// **'Light Mode'**
  String get themeModeLight;

  /// No description provided for @themeModeSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow System'**
  String get themeModeSystem;

  /// No description provided for @colorSchemeOceanBlue.
  ///
  /// In en, this message translates to:
  /// **'Ocean Blue'**
  String get colorSchemeOceanBlue;

  /// No description provided for @colorSchemeForestGreen.
  ///
  /// In en, this message translates to:
  /// **'Forest Green'**
  String get colorSchemeForestGreen;

  /// No description provided for @colorSchemeSunsetOrange.
  ///
  /// In en, this message translates to:
  /// **'Sunset Orange'**
  String get colorSchemeSunsetOrange;

  /// No description provided for @colorSchemeLavenderPurple.
  ///
  /// In en, this message translates to:
  /// **'Lavender Purple'**
  String get colorSchemeLavenderPurple;

  /// No description provided for @colorSchemeSakuraPink.
  ///
  /// In en, this message translates to:
  /// **'Sakura Pink'**
  String get colorSchemeSakuraPink;

  /// No description provided for @colorSchemeDynamic.
  ///
  /// In en, this message translates to:
  /// **'Dynamic Color'**
  String get colorSchemeDynamic;

  /// No description provided for @noData.
  ///
  /// In en, this message translates to:
  /// **'No data'**
  String get noData;

  /// No description provided for @unknownError.
  ///
  /// In en, this message translates to:
  /// **'Unknown error'**
  String get unknownError;

  /// No description provided for @networkError.
  ///
  /// In en, this message translates to:
  /// **'Network error'**
  String get networkError;

  /// No description provided for @timeout.
  ///
  /// In en, this message translates to:
  /// **'Request timeout'**
  String get timeout;

  /// No description provided for @playAll.
  ///
  /// In en, this message translates to:
  /// **'Play All'**
  String get playAll;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @downloadAll.
  ///
  /// In en, this message translates to:
  /// **'Download All'**
  String get downloadAll;

  /// No description provided for @downloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get downloading;

  /// No description provided for @downloadComplete.
  ///
  /// In en, this message translates to:
  /// **'Download complete'**
  String get downloadComplete;

  /// No description provided for @downloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get downloadFailed;

  /// No description provided for @startDownload.
  ///
  /// In en, this message translates to:
  /// **'Starting download'**
  String get startDownload;

  /// No description provided for @confirmDeleteDownload.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this download? The downloaded file will also be removed.'**
  String get confirmDeleteDownload;

  /// No description provided for @deletedSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Deleted successfully'**
  String get deletedSuccessfully;

  /// No description provided for @scanSubtitleLibrary.
  ///
  /// In en, this message translates to:
  /// **'Scan Subtitle Library'**
  String get scanSubtitleLibrary;

  /// No description provided for @scanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning...'**
  String get scanning;

  /// No description provided for @scanComplete.
  ///
  /// In en, this message translates to:
  /// **'Scan complete'**
  String get scanComplete;

  /// No description provided for @noSubtitleFiles.
  ///
  /// In en, this message translates to:
  /// **'No subtitle files found'**
  String get noSubtitleFiles;

  /// No description provided for @subtitleFilesFound.
  ///
  /// In en, this message translates to:
  /// **'Found {count} subtitle files'**
  String subtitleFilesFound(int count);

  /// No description provided for @selectDirectory.
  ///
  /// In en, this message translates to:
  /// **'Select Directory'**
  String get selectDirectory;

  /// No description provided for @privacyModeSettings.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode Settings'**
  String get privacyModeSettings;

  /// No description provided for @blurCover.
  ///
  /// In en, this message translates to:
  /// **'Blur Cover'**
  String get blurCover;

  /// No description provided for @maskTitle.
  ///
  /// In en, this message translates to:
  /// **'Mask Title'**
  String get maskTitle;

  /// No description provided for @customTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom Title'**
  String get customTitle;

  /// No description provided for @privacyModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Hide playback information in system notifications and media controls'**
  String get privacyModeDesc;

  /// No description provided for @audioFormatSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio Format Settings'**
  String get audioFormatSettingsTitle;

  /// No description provided for @preferredFormat.
  ///
  /// In en, this message translates to:
  /// **'Preferred Format'**
  String get preferredFormat;

  /// No description provided for @cacheSizeLimit.
  ///
  /// In en, this message translates to:
  /// **'Cache Size Limit'**
  String get cacheSizeLimit;

  /// No description provided for @llmApiUrl.
  ///
  /// In en, this message translates to:
  /// **'API URL'**
  String get llmApiUrl;

  /// No description provided for @llmApiKey.
  ///
  /// In en, this message translates to:
  /// **'API Key'**
  String get llmApiKey;

  /// No description provided for @llmModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get llmModel;

  /// No description provided for @llmPrompt.
  ///
  /// In en, this message translates to:
  /// **'System Prompt'**
  String get llmPrompt;

  /// No description provided for @llmConcurrency.
  ///
  /// In en, this message translates to:
  /// **'Concurrency'**
  String get llmConcurrency;

  /// No description provided for @llmTestTranslation.
  ///
  /// In en, this message translates to:
  /// **'Test Translation'**
  String get llmTestTranslation;

  /// No description provided for @llmTestSuccess.
  ///
  /// In en, this message translates to:
  /// **'Test successful'**
  String get llmTestSuccess;

  /// No description provided for @llmTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Test failed'**
  String get llmTestFailed;

  /// No description provided for @subtitleTimingAdjustment.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Timing Adjustment'**
  String get subtitleTimingAdjustment;

  /// No description provided for @playerLyricStyle.
  ///
  /// In en, this message translates to:
  /// **'Player Lyrics Style'**
  String get playerLyricStyle;

  /// No description provided for @floatingLyricStyle.
  ///
  /// In en, this message translates to:
  /// **'Floating Lyrics Style'**
  String get floatingLyricStyle;

  /// No description provided for @fontSize.
  ///
  /// In en, this message translates to:
  /// **'Font Size'**
  String get fontSize;

  /// No description provided for @fontColor.
  ///
  /// In en, this message translates to:
  /// **'Font Color'**
  String get fontColor;

  /// No description provided for @backgroundColor.
  ///
  /// In en, this message translates to:
  /// **'Background Color'**
  String get backgroundColor;

  /// No description provided for @transparency.
  ///
  /// In en, this message translates to:
  /// **'Transparency'**
  String get transparency;

  /// No description provided for @windowSize.
  ///
  /// In en, this message translates to:
  /// **'Window Size'**
  String get windowSize;

  /// No description provided for @playerButtonSettings.
  ///
  /// In en, this message translates to:
  /// **'Player Button Settings'**
  String get playerButtonSettings;

  /// No description provided for @showButton.
  ///
  /// In en, this message translates to:
  /// **'Show Button'**
  String get showButton;

  /// No description provided for @buttonOrder.
  ///
  /// In en, this message translates to:
  /// **'Button Order'**
  String get buttonOrder;

  /// No description provided for @workCardDisplaySettings.
  ///
  /// In en, this message translates to:
  /// **'Work Card Display Settings'**
  String get workCardDisplaySettings;

  /// No description provided for @showTags.
  ///
  /// In en, this message translates to:
  /// **'Show Tags'**
  String get showTags;

  /// No description provided for @showVa.
  ///
  /// In en, this message translates to:
  /// **'Show Voice Actors'**
  String get showVa;

  /// No description provided for @showRating.
  ///
  /// In en, this message translates to:
  /// **'Show Rating'**
  String get showRating;

  /// No description provided for @showPrice.
  ///
  /// In en, this message translates to:
  /// **'Show Price'**
  String get showPrice;

  /// No description provided for @compact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get compact;

  /// No description provided for @medium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get medium;

  /// No description provided for @full.
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get full;

  /// No description provided for @workDetailDisplaySettings.
  ///
  /// In en, this message translates to:
  /// **'Work Detail Display Settings'**
  String get workDetailDisplaySettings;

  /// No description provided for @infoSectionVisibility.
  ///
  /// In en, this message translates to:
  /// **'Info Section Visibility'**
  String get infoSectionVisibility;

  /// No description provided for @imageSize.
  ///
  /// In en, this message translates to:
  /// **'Image Size'**
  String get imageSize;

  /// No description provided for @showMetadata.
  ///
  /// In en, this message translates to:
  /// **'Show Metadata'**
  String get showMetadata;

  /// No description provided for @relatedRecommendations.
  ///
  /// In en, this message translates to:
  /// **'Related Works'**
  String get relatedRecommendations;

  /// No description provided for @myTabsDisplaySettings.
  ///
  /// In en, this message translates to:
  /// **'\"Audio\" Page Settings'**
  String get myTabsDisplaySettings;

  /// No description provided for @showTab.
  ///
  /// In en, this message translates to:
  /// **'Show Tab'**
  String get showTab;

  /// No description provided for @tabOrder.
  ///
  /// In en, this message translates to:
  /// **'Tab Order'**
  String get tabOrder;

  /// No description provided for @blockedItems.
  ///
  /// In en, this message translates to:
  /// **'Blocked Items'**
  String get blockedItems;

  /// No description provided for @blockedTags.
  ///
  /// In en, this message translates to:
  /// **'Blocked Tags'**
  String get blockedTags;

  /// No description provided for @blockedVas.
  ///
  /// In en, this message translates to:
  /// **'Blocked Voice Actors'**
  String get blockedVas;

  /// No description provided for @blockedCircles.
  ///
  /// In en, this message translates to:
  /// **'Blocked Circles'**
  String get blockedCircles;

  /// No description provided for @unblock.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get unblock;

  /// No description provided for @noBlockedItems.
  ///
  /// In en, this message translates to:
  /// **'No blocked items'**
  String get noBlockedItems;

  /// No description provided for @clearCache.
  ///
  /// In en, this message translates to:
  /// **'Clear Cache'**
  String get clearCache;

  /// No description provided for @clearCacheConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to clear all cache?'**
  String get clearCacheConfirm;

  /// No description provided for @cacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Cache cleared'**
  String get cacheCleared;

  /// No description provided for @imagePreview.
  ///
  /// In en, this message translates to:
  /// **'Image Preview'**
  String get imagePreview;

  /// No description provided for @saveImage.
  ///
  /// In en, this message translates to:
  /// **'Save Image'**
  String get saveImage;

  /// No description provided for @imageSaved.
  ///
  /// In en, this message translates to:
  /// **'Image saved'**
  String get imageSaved;

  /// No description provided for @saveImageFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed'**
  String get saveImageFailed;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get logout;

  /// No description provided for @logoutConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to logout?'**
  String get logoutConfirm;

  /// No description provided for @openInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in Browser'**
  String get openInBrowser;

  /// No description provided for @copyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy Link'**
  String get copyLink;

  /// No description provided for @linkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get linkCopied;

  /// No description provided for @ratingDistribution.
  ///
  /// In en, this message translates to:
  /// **'Rating Distribution'**
  String get ratingDistribution;

  /// No description provided for @reviewsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} reviews'**
  String reviewsCount(int count);

  /// No description provided for @ratingsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} ratings total'**
  String ratingsCount(int count);

  /// No description provided for @myReviews.
  ///
  /// In en, this message translates to:
  /// **'My Reviews'**
  String get myReviews;

  /// No description provided for @noReviews.
  ///
  /// In en, this message translates to:
  /// **'No reviews'**
  String get noReviews;

  /// No description provided for @writeReview.
  ///
  /// In en, this message translates to:
  /// **'Write Review'**
  String get writeReview;

  /// No description provided for @editReview.
  ///
  /// In en, this message translates to:
  /// **'Edit Review'**
  String get editReview;

  /// No description provided for @deleteReview.
  ///
  /// In en, this message translates to:
  /// **'Delete Review'**
  String get deleteReview;

  /// No description provided for @deleteReviewConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this review?'**
  String get deleteReviewConfirm;

  /// No description provided for @reviewDeleted.
  ///
  /// In en, this message translates to:
  /// **'Review deleted'**
  String get reviewDeleted;

  /// No description provided for @reviewContent.
  ///
  /// In en, this message translates to:
  /// **'Review content'**
  String get reviewContent;

  /// No description provided for @enterReviewContent.
  ///
  /// In en, this message translates to:
  /// **'Enter review content...'**
  String get enterReviewContent;

  /// No description provided for @submitReview.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get submitReview;

  /// No description provided for @reviewSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Review submitted'**
  String get reviewSubmitted;

  /// No description provided for @reviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Review failed: {error}'**
  String reviewFailed(String error);

  /// No description provided for @notificationPermission.
  ///
  /// In en, this message translates to:
  /// **'Notification Permission'**
  String get notificationPermission;

  /// No description provided for @mediaPermission.
  ///
  /// In en, this message translates to:
  /// **'Media Library Permission'**
  String get mediaPermission;

  /// No description provided for @storagePermission.
  ///
  /// In en, this message translates to:
  /// **'Storage Permission'**
  String get storagePermission;

  /// No description provided for @granted.
  ///
  /// In en, this message translates to:
  /// **'Granted'**
  String get granted;

  /// No description provided for @denied.
  ///
  /// In en, this message translates to:
  /// **'Denied'**
  String get denied;

  /// No description provided for @requestPermission.
  ///
  /// In en, this message translates to:
  /// **'Request'**
  String get requestPermission;

  /// No description provided for @localDownloads.
  ///
  /// In en, this message translates to:
  /// **'Local Downloads'**
  String get localDownloads;

  /// No description provided for @offlinePlayback.
  ///
  /// In en, this message translates to:
  /// **'Offline Playback'**
  String get offlinePlayback;

  /// No description provided for @noDownloadedWorks.
  ///
  /// In en, this message translates to:
  /// **'No downloaded works'**
  String get noDownloadedWorks;

  /// No description provided for @updateAvailable.
  ///
  /// In en, this message translates to:
  /// **'Update Available'**
  String get updateAvailable;

  /// No description provided for @ignoreThisVersion.
  ///
  /// In en, this message translates to:
  /// **'Ignore this version'**
  String get ignoreThisVersion;

  /// No description provided for @remindLater.
  ///
  /// In en, this message translates to:
  /// **'Remind Later'**
  String get remindLater;

  /// No description provided for @updateNow.
  ///
  /// In en, this message translates to:
  /// **'Update Now'**
  String get updateNow;

  /// No description provided for @fetchFailed.
  ///
  /// In en, this message translates to:
  /// **'Fetch failed'**
  String get fetchFailed;

  /// No description provided for @operationFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Operation failed: {error}'**
  String operationFailedWithError(String error);

  /// No description provided for @aboutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Check updates, licenses, etc.'**
  String get aboutSubtitle;

  /// No description provided for @currentCacheSize.
  ///
  /// In en, this message translates to:
  /// **'Current Cache Size'**
  String get currentCacheSize;

  /// No description provided for @cacheLimitLabelMB.
  ///
  /// In en, this message translates to:
  /// **'Limit: {size}MB'**
  String cacheLimitLabelMB(int size);

  /// No description provided for @cacheUsagePercent.
  ///
  /// In en, this message translates to:
  /// **'Usage'**
  String get cacheUsagePercent;

  /// No description provided for @autoCleanTitle.
  ///
  /// In en, this message translates to:
  /// **'Auto Clean Info'**
  String get autoCleanTitle;

  /// No description provided for @autoCleanDescription.
  ///
  /// In en, this message translates to:
  /// **'• Cache is auto-cleaned when exceeding the limit\n• Deletes until cache drops to 80% of limit\n• Uses Least Recently Used (LRU) strategy'**
  String get autoCleanDescription;

  /// No description provided for @autoCleanDescriptionShort.
  ///
  /// In en, this message translates to:
  /// **'• Cache is auto-cleaned when exceeding the limit\n• Deletes until cache drops to 80% of limit'**
  String get autoCleanDescriptionShort;

  /// No description provided for @confirmClear.
  ///
  /// In en, this message translates to:
  /// **'Confirm Clear'**
  String get confirmClear;

  /// No description provided for @confirmClearCacheMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to clear all cache? This action cannot be undone.'**
  String get confirmClearCacheMessage;

  /// No description provided for @clearCacheFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Clear cache failed: {error}'**
  String clearCacheFailedWithError(String error);

  /// No description provided for @hasNewVersion.
  ///
  /// In en, this message translates to:
  /// **'New version'**
  String get hasNewVersion;

  /// No description provided for @themeMode.
  ///
  /// In en, this message translates to:
  /// **'Theme Mode'**
  String get themeMode;

  /// No description provided for @colorTheme.
  ///
  /// In en, this message translates to:
  /// **'Color Theme'**
  String get colorTheme;

  /// No description provided for @themePreview.
  ///
  /// In en, this message translates to:
  /// **'Theme Preview'**
  String get themePreview;

  /// No description provided for @themeModeSystemDesc.
  ///
  /// In en, this message translates to:
  /// **'Automatically adapt to system dark/light mode'**
  String get themeModeSystemDesc;

  /// No description provided for @themeModeLightDesc.
  ///
  /// In en, this message translates to:
  /// **'Always use light theme'**
  String get themeModeLightDesc;

  /// No description provided for @themeModeDarkDesc.
  ///
  /// In en, this message translates to:
  /// **'Always use dark theme'**
  String get themeModeDarkDesc;

  /// No description provided for @colorSchemeOceanBlueDesc.
  ///
  /// In en, this message translates to:
  /// **'Blue, blue, blue!'**
  String get colorSchemeOceanBlueDesc;

  /// No description provided for @colorSchemeSakuraPinkDesc.
  ///
  /// In en, this message translates to:
  /// **'( ゜- ゜)つロ Cheers~'**
  String get colorSchemeSakuraPinkDesc;

  /// No description provided for @colorSchemeSunsetOrangeDesc.
  ///
  /// In en, this message translates to:
  /// **'Themes are a must ✍🏻✍🏻✍🏻'**
  String get colorSchemeSunsetOrangeDesc;

  /// No description provided for @colorSchemeLavenderPurpleDesc.
  ///
  /// In en, this message translates to:
  /// **'Bro, bro...'**
  String get colorSchemeLavenderPurpleDesc;

  /// No description provided for @colorSchemeForestGreenDesc.
  ///
  /// In en, this message translates to:
  /// **'Green, green, green'**
  String get colorSchemeForestGreenDesc;

  /// No description provided for @colorSchemeDynamicDesc.
  ///
  /// In en, this message translates to:
  /// **'Follow the current track artwork, using system colors when unavailable'**
  String get colorSchemeDynamicDesc;

  /// No description provided for @primaryContainer.
  ///
  /// In en, this message translates to:
  /// **'Primary Container'**
  String get primaryContainer;

  /// No description provided for @secondaryContainer.
  ///
  /// In en, this message translates to:
  /// **'Secondary Container'**
  String get secondaryContainer;

  /// No description provided for @tertiaryContainer.
  ///
  /// In en, this message translates to:
  /// **'Tertiary Container'**
  String get tertiaryContainer;

  /// No description provided for @surfaceColor.
  ///
  /// In en, this message translates to:
  /// **'Surface'**
  String get surfaceColor;

  /// No description provided for @playerButtonSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Player button order'**
  String get playerButtonSettingsSubtitle;

  /// No description provided for @playerLyricStyleSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Mini and fullscreen lyric styles'**
  String get playerLyricStyleSubtitle;

  /// No description provided for @subtitleSpringPreset.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Spring Preset'**
  String get subtitleSpringPreset;

  /// No description provided for @subtitleSpringPresetDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get subtitleSpringPresetDefault;

  /// No description provided for @subtitleSpringPresetSmooth.
  ///
  /// In en, this message translates to:
  /// **'Smooth'**
  String get subtitleSpringPresetSmooth;

  /// No description provided for @subtitleSpringPresetResponsive.
  ///
  /// In en, this message translates to:
  /// **'Responsive'**
  String get subtitleSpringPresetResponsive;

  /// No description provided for @subtitleSpringPresetJello.
  ///
  /// In en, this message translates to:
  /// **'Jello'**
  String get subtitleSpringPresetJello;

  /// No description provided for @subtitleSpringPresetHeavy.
  ///
  /// In en, this message translates to:
  /// **'Heavy'**
  String get subtitleSpringPresetHeavy;

  /// No description provided for @subtitleSpringPresetNoBounce.
  ///
  /// In en, this message translates to:
  /// **'No Bounce'**
  String get subtitleSpringPresetNoBounce;

  /// No description provided for @workDetailDisplaySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Detail page content'**
  String get workDetailDisplaySubtitle;

  /// No description provided for @workCardDisplaySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Work card content'**
  String get workCardDisplaySubtitle;

  /// No description provided for @myTabsDisplaySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tabs shown on Audio'**
  String get myTabsDisplaySubtitle;

  /// No description provided for @pageSizeSettings.
  ///
  /// In en, this message translates to:
  /// **'Items Per Page'**
  String get pageSizeSettings;

  /// No description provided for @pageSizeCurrent.
  ///
  /// In en, this message translates to:
  /// **'{size} items per page'**
  String pageSizeCurrent(int size);

  /// No description provided for @currentSettingLabel.
  ///
  /// In en, this message translates to:
  /// **'Current: {value}'**
  String currentSettingLabel(String value);

  /// No description provided for @setToValue.
  ///
  /// In en, this message translates to:
  /// **'Set to: {value}'**
  String setToValue(String value);

  /// No description provided for @llmConfigRequiredMessage.
  ///
  /// In en, this message translates to:
  /// **'LLM translation requires an API Key. Please configure it in settings first.'**
  String get llmConfigRequiredMessage;

  /// No description provided for @autoSwitchedToLlm.
  ///
  /// In en, this message translates to:
  /// **'Auto-switched to: LLM Translation'**
  String get autoSwitchedToLlm;

  /// No description provided for @translationDescGoogle.
  ///
  /// In en, this message translates to:
  /// **'Requires Google services'**
  String get translationDescGoogle;

  /// No description provided for @translationDescYoudao.
  ///
  /// In en, this message translates to:
  /// **'Uses the current network'**
  String get translationDescYoudao;

  /// No description provided for @translationDescMicrosoft.
  ///
  /// In en, this message translates to:
  /// **'Uses the current network'**
  String get translationDescMicrosoft;

  /// No description provided for @translationDescLlm.
  ///
  /// In en, this message translates to:
  /// **'Requires an OpenAI-compatible API'**
  String get translationDescLlm;

  /// No description provided for @audioPassthroughDescAndroid.
  ///
  /// In en, this message translates to:
  /// **'Send raw AC3/DTS audio to an external decoder'**
  String get audioPassthroughDescAndroid;

  /// No description provided for @permissionExplanation.
  ///
  /// In en, this message translates to:
  /// **'Permission Explanation'**
  String get permissionExplanation;

  /// No description provided for @backgroundRunningPermission.
  ///
  /// In en, this message translates to:
  /// **'Background Running Permission'**
  String get backgroundRunningPermission;

  /// No description provided for @notificationPermissionDesc.
  ///
  /// In en, this message translates to:
  /// **'Used for showing media playback notification, allowing control from lock screen and notification bar.'**
  String get notificationPermissionDesc;

  /// No description provided for @backgroundRunningPermissionDesc.
  ///
  /// In en, this message translates to:
  /// **'Exempts app from battery optimization to ensure audio continues playing in background.'**
  String get backgroundRunningPermissionDesc;

  /// No description provided for @notificationGrantedStatus.
  ///
  /// In en, this message translates to:
  /// **'Granted - Can show playback notification and controls'**
  String get notificationGrantedStatus;

  /// No description provided for @notificationDeniedStatus.
  ///
  /// In en, this message translates to:
  /// **'Not granted - Tap to request permission'**
  String get notificationDeniedStatus;

  /// No description provided for @backgroundGrantedStatus.
  ///
  /// In en, this message translates to:
  /// **'Granted - App can run continuously in background'**
  String get backgroundGrantedStatus;

  /// No description provided for @backgroundDeniedStatus.
  ///
  /// In en, this message translates to:
  /// **'Not granted - Tap to request permission'**
  String get backgroundDeniedStatus;

  /// No description provided for @notificationPermissionGranted.
  ///
  /// In en, this message translates to:
  /// **'Notification permission granted'**
  String get notificationPermissionGranted;

  /// No description provided for @notificationPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Notification permission denied'**
  String get notificationPermissionDenied;

  /// No description provided for @requestNotificationFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to request notification permission: {error}'**
  String requestNotificationFailed(String error);

  /// No description provided for @backgroundPermissionGranted.
  ///
  /// In en, this message translates to:
  /// **'Background running permission granted'**
  String get backgroundPermissionGranted;

  /// No description provided for @backgroundPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Background running permission denied'**
  String get backgroundPermissionDenied;

  /// No description provided for @requestBackgroundFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to request background permission: {error}'**
  String requestBackgroundFailed(String error);

  /// No description provided for @permissionRequired.
  ///
  /// In en, this message translates to:
  /// **'{permission} Required'**
  String permissionRequired(String permission);

  /// No description provided for @permissionPermanentlyDenied.
  ///
  /// In en, this message translates to:
  /// **'{permission} has been permanently denied. Please enable it manually in system settings.'**
  String permissionPermanentlyDenied(String permission);

  /// No description provided for @openSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get openSettings;

  /// No description provided for @permissionsAndroidOnly.
  ///
  /// In en, this message translates to:
  /// **'Permission management is only available on Android'**
  String get permissionsAndroidOnly;

  /// No description provided for @permissionsNotNeeded.
  ///
  /// In en, this message translates to:
  /// **'Other platforms do not require manual permission management'**
  String get permissionsNotNeeded;

  /// No description provided for @refreshPermissionStatus.
  ///
  /// In en, this message translates to:
  /// **'Refresh permission status'**
  String get refreshPermissionStatus;

  /// No description provided for @deleteFileConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete \"{fileName}\"?'**
  String deleteFileConfirm(String fileName);

  /// No description provided for @deleteSelectedFilesConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {count} selected files?'**
  String deleteSelectedFilesConfirm(int count);

  /// No description provided for @deleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get deleted;

  /// No description provided for @cannotOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Cannot open folder: {path}'**
  String cannotOpenFolder(String path);

  /// No description provided for @openFolderFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to open folder: {error}'**
  String openFolderFailed(String error);

  /// No description provided for @reloadingFromDisk.
  ///
  /// In en, this message translates to:
  /// **'Reloading from disk...'**
  String get reloadingFromDisk;

  /// No description provided for @refreshComplete.
  ///
  /// In en, this message translates to:
  /// **'Refresh complete'**
  String get refreshComplete;

  /// No description provided for @refreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Refresh failed: {error}'**
  String refreshFailed(String error);

  /// No description provided for @deleteSelectedWorksConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {count} selected works?'**
  String deleteSelectedWorksConfirm(int count);

  /// No description provided for @partialDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Partial deletion failed: {error}'**
  String partialDeleteFailed(String error);

  /// No description provided for @deletedNOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Deleted {success}/{total} tasks'**
  String deletedNOfTotal(int success, int total);

  /// No description provided for @deleteFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Deletion failed: {error}'**
  String deleteFailedWithError(String error);

  /// No description provided for @noWorkMetadataForOffline.
  ///
  /// In en, this message translates to:
  /// **'This download has no saved work details and cannot be viewed offline'**
  String get noWorkMetadataForOffline;

  /// No description provided for @openWorkDetailFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to open work detail: {error}'**
  String openWorkDetailFailed(String error);

  /// No description provided for @noLocalDownloads.
  ///
  /// In en, this message translates to:
  /// **'No local downloads'**
  String get noLocalDownloads;

  /// No description provided for @exitSelection.
  ///
  /// In en, this message translates to:
  /// **'Exit selection'**
  String get exitSelection;

  /// No description provided for @pressBackAgainToExit.
  ///
  /// In en, this message translates to:
  /// **'Press back again to exit'**
  String get pressBackAgainToExit;

  /// No description provided for @reload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get reload;

  /// No description provided for @openFolder.
  ///
  /// In en, this message translates to:
  /// **'Open Folder'**
  String get openFolder;

  /// No description provided for @playlistLink.
  ///
  /// In en, this message translates to:
  /// **'Playlist Link'**
  String get playlistLink;

  /// No description provided for @playlistLinkHint.
  ///
  /// In en, this message translates to:
  /// **'Paste playlist link, e.g.:\nhttps://www.asmr.one/playlist?id=...'**
  String get playlistLinkHint;

  /// No description provided for @unrecognizedPlaylistLink.
  ///
  /// In en, this message translates to:
  /// **'Unrecognized playlist link or ID'**
  String get unrecognizedPlaylistLink;

  /// No description provided for @addingPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Adding playlist...'**
  String get addingPlaylist;

  /// No description provided for @playlistAddedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Playlist added successfully'**
  String get playlistAddedSuccess;

  /// No description provided for @addFailed.
  ///
  /// In en, this message translates to:
  /// **'Add failed'**
  String get addFailed;

  /// No description provided for @playlistNotFound.
  ///
  /// In en, this message translates to:
  /// **'Playlist does not exist or has been deleted'**
  String get playlistNotFound;

  /// No description provided for @noPermissionToAccessPlaylist.
  ///
  /// In en, this message translates to:
  /// **'No permission to access this playlist'**
  String get noPermissionToAccessPlaylist;

  /// No description provided for @networkConnectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Network connection failed, please check network'**
  String get networkConnectionFailed;

  /// No description provided for @addFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Add failed: {error}'**
  String addFailedWithError(String error);

  /// No description provided for @creatingPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Creating playlist...'**
  String get creatingPlaylist;

  /// No description provided for @playlistCreatedSuccess.
  ///
  /// In en, this message translates to:
  /// **'Playlist \"{name}\" created successfully'**
  String playlistCreatedSuccess(String name);

  /// No description provided for @createFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Creation failed: {error}'**
  String createFailedWithError(String error);

  /// No description provided for @noPlaylists.
  ///
  /// In en, this message translates to:
  /// **'No playlists'**
  String get noPlaylists;

  /// No description provided for @noPlaylistsDescription.
  ///
  /// In en, this message translates to:
  /// **'You haven\'t created or favorited any playlists yet'**
  String get noPlaylistsDescription;

  /// No description provided for @myPlaylists.
  ///
  /// In en, this message translates to:
  /// **'My Playlists'**
  String get myPlaylists;

  /// No description provided for @totalNItems.
  ///
  /// In en, this message translates to:
  /// **'{count} items total'**
  String totalNItems(int count);

  /// No description provided for @systemPlaylistCannotDelete.
  ///
  /// In en, this message translates to:
  /// **'System playlists cannot be deleted'**
  String get systemPlaylistCannotDelete;

  /// No description provided for @deletePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Delete Playlist'**
  String get deletePlaylist;

  /// No description provided for @unfavoritePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Unfavorite Playlist'**
  String get unfavoritePlaylist;

  /// No description provided for @deletePlaylistConfirm.
  ///
  /// In en, this message translates to:
  /// **'Deletion is irreversible. Users who favorited this playlist will lose access. Are you sure?'**
  String get deletePlaylistConfirm;

  /// No description provided for @unfavoritePlaylistConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to unfavorite \"{name}\"?'**
  String unfavoritePlaylistConfirm(String name);

  /// No description provided for @unfavorite.
  ///
  /// In en, this message translates to:
  /// **'Unfavorite'**
  String get unfavorite;

  /// No description provided for @deleting.
  ///
  /// In en, this message translates to:
  /// **'Deleting...'**
  String get deleting;

  /// No description provided for @deleteSuccess.
  ///
  /// In en, this message translates to:
  /// **'Deleted successfully'**
  String get deleteSuccess;

  /// No description provided for @onlyOwnerCanEdit.
  ///
  /// In en, this message translates to:
  /// **'Only the playlist owner can edit'**
  String get onlyOwnerCanEdit;

  /// No description provided for @editPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Edit Playlist'**
  String get editPlaylist;

  /// No description provided for @playlistNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Playlist name cannot be empty'**
  String get playlistNameRequired;

  /// No description provided for @privacyDescPrivate.
  ///
  /// In en, this message translates to:
  /// **'Only you can view'**
  String get privacyDescPrivate;

  /// No description provided for @privacyDescUnlisted.
  ///
  /// In en, this message translates to:
  /// **'Only people with the link can view'**
  String get privacyDescUnlisted;

  /// No description provided for @privacyDescPublic.
  ///
  /// In en, this message translates to:
  /// **'Anyone can view'**
  String get privacyDescPublic;

  /// No description provided for @addWorks.
  ///
  /// In en, this message translates to:
  /// **'Add Works'**
  String get addWorks;

  /// No description provided for @addWorksInputHint.
  ///
  /// In en, this message translates to:
  /// **'Enter text containing work IDs, RJ numbers will be auto-detected'**
  String get addWorksInputHint;

  /// No description provided for @workId.
  ///
  /// In en, this message translates to:
  /// **'Work ID'**
  String get workId;

  /// No description provided for @workIdHint.
  ///
  /// In en, this message translates to:
  /// **'e.g.: RJ123456\nrj233333'**
  String get workIdHint;

  /// No description provided for @detectedNWorkIds.
  ///
  /// In en, this message translates to:
  /// **'Detected {count} work IDs'**
  String detectedNWorkIds(int count);

  /// No description provided for @addNWorks.
  ///
  /// In en, this message translates to:
  /// **'Add {count}'**
  String addNWorks(int count);

  /// No description provided for @noValidWorkIds.
  ///
  /// In en, this message translates to:
  /// **'No valid work IDs found (starting with RJ)'**
  String get noValidWorkIds;

  /// No description provided for @addingNWorks.
  ///
  /// In en, this message translates to:
  /// **'Adding {count} works...'**
  String addingNWorks(int count);

  /// No description provided for @addedNWorksSuccess.
  ///
  /// In en, this message translates to:
  /// **'Successfully added {count} works'**
  String addedNWorksSuccess(int count);

  /// No description provided for @removeWork.
  ///
  /// In en, this message translates to:
  /// **'Remove Work'**
  String get removeWork;

  /// No description provided for @removeWorkConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to remove \"{title}\" from the playlist?'**
  String removeWorkConfirm(String title);

  /// No description provided for @removeSuccess.
  ///
  /// In en, this message translates to:
  /// **'Removed successfully'**
  String get removeSuccess;

  /// No description provided for @removeFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Remove failed: {error}'**
  String removeFailedWithError(String error);

  /// No description provided for @saving.
  ///
  /// In en, this message translates to:
  /// **'Saving...'**
  String get saving;

  /// No description provided for @saveSuccess.
  ///
  /// In en, this message translates to:
  /// **'Saved successfully'**
  String get saveSuccess;

  /// No description provided for @saveFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String saveFailedWithError(String error);

  /// No description provided for @noWorks.
  ///
  /// In en, this message translates to:
  /// **'No works'**
  String get noWorks;

  /// No description provided for @playlistNoWorksDescription.
  ///
  /// In en, this message translates to:
  /// **'No works have been added to this playlist yet'**
  String get playlistNoWorksDescription;

  /// No description provided for @lastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last updated'**
  String get lastUpdated;

  /// No description provided for @createdTime.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get createdTime;

  /// No description provided for @nWorksCount.
  ///
  /// In en, this message translates to:
  /// **'{count} works'**
  String nWorksCount(int count);

  /// No description provided for @nPlaysCount.
  ///
  /// In en, this message translates to:
  /// **'{count} plays'**
  String nPlaysCount(int count);

  /// No description provided for @removeFromPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Remove from playlist'**
  String get removeFromPlaylist;

  /// No description provided for @checkNetworkOrRetry.
  ///
  /// In en, this message translates to:
  /// **'Please check your network connection or try again later'**
  String get checkNetworkOrRetry;

  /// No description provided for @reachedEnd.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached the end~'**
  String get reachedEnd;

  /// No description provided for @excludedNWorks.
  ///
  /// In en, this message translates to:
  /// **'Excluded {count} works'**
  String excludedNWorks(int count);

  /// No description provided for @pageExcludedNWorks.
  ///
  /// In en, this message translates to:
  /// **'This page excluded {count} works'**
  String pageExcludedNWorks(int count);

  /// No description provided for @noSubtitlesAvailable.
  ///
  /// In en, this message translates to:
  /// **'No subtitles available'**
  String get noSubtitlesAvailable;

  /// No description provided for @translateLyrics.
  ///
  /// In en, this message translates to:
  /// **'Translate lyrics'**
  String get translateLyrics;

  /// No description provided for @fullscreenLyrics.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen lyrics'**
  String get fullscreenLyrics;

  /// No description provided for @showOriginalLyrics.
  ///
  /// In en, this message translates to:
  /// **'Show original'**
  String get showOriginalLyrics;

  /// No description provided for @showTranslatedLyrics.
  ///
  /// In en, this message translates to:
  /// **'Show translation'**
  String get showTranslatedLyrics;

  /// No description provided for @translatingLyrics.
  ///
  /// In en, this message translates to:
  /// **'Translating...'**
  String get translatingLyrics;

  /// No description provided for @lyricTranslationFailed.
  ///
  /// In en, this message translates to:
  /// **'Lyric translation failed'**
  String get lyricTranslationFailed;

  /// No description provided for @lyricTranslationConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Translate the currently playing lyrics and show the result immediately. When automatic saving is enabled, the same-name .lrc file in the subtitle library will be overwritten. Switching tracks during translation discards the result.'**
  String get lyricTranslationConfirmMessage;

  /// No description provided for @unlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get unlock;

  /// No description provided for @backToCover.
  ///
  /// In en, this message translates to:
  /// **'Back to cover'**
  String get backToCover;

  /// No description provided for @floatingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Floating Subtitle'**
  String get floatingSubtitle;

  /// No description provided for @playlistEmpty.
  ///
  /// In en, this message translates to:
  /// **'Playback queue is empty'**
  String get playlistEmpty;

  /// No description provided for @gotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get gotIt;

  /// No description provided for @nMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String nMinutes(int count);

  /// No description provided for @nHours.
  ///
  /// In en, this message translates to:
  /// **'{count} hr'**
  String nHours(int count);

  /// No description provided for @titleLabel.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get titleLabel;

  /// No description provided for @rjNumberLabel.
  ///
  /// In en, this message translates to:
  /// **'RJ Number'**
  String get rjNumberLabel;

  /// No description provided for @workIdLabel.
  ///
  /// In en, this message translates to:
  /// **'Work ID'**
  String get workIdLabel;

  /// No description provided for @tapToViewRatingDetail.
  ///
  /// In en, this message translates to:
  /// **'Tap to view rating details'**
  String get tapToViewRatingDetail;

  /// No description provided for @priceInYen.
  ///
  /// In en, this message translates to:
  /// **'{price} Yen'**
  String priceInYen(int price);

  /// No description provided for @soldCount.
  ///
  /// In en, this message translates to:
  /// **'Sold: {count}'**
  String soldCount(String count);

  /// No description provided for @circleAndVaSection.
  ///
  /// In en, this message translates to:
  /// **'Circle | Voice Actors'**
  String get circleAndVaSection;

  /// No description provided for @subtitleBadge.
  ///
  /// In en, this message translates to:
  /// **'Subtitle'**
  String get subtitleBadge;

  /// No description provided for @otherEditions.
  ///
  /// In en, this message translates to:
  /// **'Other Editions'**
  String get otherEditions;

  /// No description provided for @tenThousandSuffix.
  ///
  /// In en, this message translates to:
  /// **'{count}k'**
  String tenThousandSuffix(String count);

  /// No description provided for @packingWork.
  ///
  /// In en, this message translates to:
  /// **'Packing work...'**
  String get packingWork;

  /// No description provided for @workDirectoryNotExist.
  ///
  /// In en, this message translates to:
  /// **'Work directory does not exist'**
  String get workDirectoryNotExist;

  /// No description provided for @packingFailed.
  ///
  /// In en, this message translates to:
  /// **'Packing failed'**
  String get packingFailed;

  /// No description provided for @exportSuccess.
  ///
  /// In en, this message translates to:
  /// **'Export successful: {path}'**
  String exportSuccess(String path);

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String exportFailed(String error);

  /// No description provided for @exportAsZip.
  ///
  /// In en, this message translates to:
  /// **'Export as ZIP'**
  String get exportAsZip;

  /// No description provided for @offlineBadge.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get offlineBadge;

  /// No description provided for @loadFilesFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load files: {error}'**
  String loadFilesFailed(String error);

  /// No description provided for @unknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get unknown;

  /// No description provided for @noPlayableAudioFiles.
  ///
  /// In en, this message translates to:
  /// **'No playable audio files found'**
  String get noPlayableAudioFiles;

  /// No description provided for @cannotFindAudioFile.
  ///
  /// In en, this message translates to:
  /// **'Cannot find audio file: {title}'**
  String cannotFindAudioFile(String title);

  /// No description provided for @nowPlayingNOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Now playing: {title} ({current}/{total})'**
  String nowPlayingNOfTotal(String title, int current, int total);

  /// No description provided for @noAudioCannotLoadSubtitle.
  ///
  /// In en, this message translates to:
  /// **'No audio playing, cannot load subtitle'**
  String get noAudioCannotLoadSubtitle;

  /// No description provided for @loadSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Load Subtitle'**
  String get loadSubtitle;

  /// No description provided for @loadSubtitleConfirm.
  ///
  /// In en, this message translates to:
  /// **'Load this file as subtitle for the current audio?'**
  String get loadSubtitleConfirm;

  /// No description provided for @subtitleFile.
  ///
  /// In en, this message translates to:
  /// **'Subtitle file'**
  String get subtitleFile;

  /// No description provided for @currentAudio.
  ///
  /// In en, this message translates to:
  /// **'Current audio'**
  String get currentAudio;

  /// No description provided for @subtitleAutoRestoreNote.
  ///
  /// In en, this message translates to:
  /// **'Subtitle will auto-restore to default matching when switching audio'**
  String get subtitleAutoRestoreNote;

  /// No description provided for @confirmLoad.
  ///
  /// In en, this message translates to:
  /// **'Confirm Load'**
  String get confirmLoad;

  /// No description provided for @loadingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Loading subtitle...'**
  String get loadingSubtitle;

  /// No description provided for @subtitleLoadSuccess.
  ///
  /// In en, this message translates to:
  /// **'Subtitle loaded: {title}'**
  String subtitleLoadSuccess(String title);

  /// No description provided for @subtitleLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Subtitle load failed: {error}'**
  String subtitleLoadFailed(String error);

  /// No description provided for @cannotPreviewImageMissingInfo.
  ///
  /// In en, this message translates to:
  /// **'Cannot preview image: missing required info'**
  String get cannotPreviewImageMissingInfo;

  /// No description provided for @cannotFindImageFile.
  ///
  /// In en, this message translates to:
  /// **'Cannot find image file'**
  String get cannotFindImageFile;

  /// No description provided for @cannotPreviewTextMissingInfo.
  ///
  /// In en, this message translates to:
  /// **'Cannot preview text: missing required info'**
  String get cannotPreviewTextMissingInfo;

  /// No description provided for @cannotPreviewPdfMissingInfo.
  ///
  /// In en, this message translates to:
  /// **'Cannot preview PDF: missing required info'**
  String get cannotPreviewPdfMissingInfo;

  /// No description provided for @cannotPlayVideoMissingId.
  ///
  /// In en, this message translates to:
  /// **'Cannot play video: missing file ID'**
  String get cannotPlayVideoMissingId;

  /// No description provided for @cannotPlayVideoMissingParams.
  ///
  /// In en, this message translates to:
  /// **'Cannot play video: missing required parameters'**
  String get cannotPlayVideoMissingParams;

  /// No description provided for @cannotPlayDirectly.
  ///
  /// In en, this message translates to:
  /// **'Cannot play directly'**
  String get cannotPlayDirectly;

  /// No description provided for @noVideoPlayerFound.
  ///
  /// In en, this message translates to:
  /// **'No supported video player found on this device.'**
  String get noVideoPlayerFound;

  /// No description provided for @youCan.
  ///
  /// In en, this message translates to:
  /// **'You can:'**
  String get youCan;

  /// No description provided for @copyLinkToExternalPlayer.
  ///
  /// In en, this message translates to:
  /// **'1. Copy the link to an external player (e.g. MX Player, VLC)'**
  String get copyLinkToExternalPlayer;

  /// No description provided for @openInBrowserOption.
  ///
  /// In en, this message translates to:
  /// **'2. Open in browser'**
  String get openInBrowserOption;

  /// No description provided for @playVideoError.
  ///
  /// In en, this message translates to:
  /// **'Error playing video: {error}'**
  String playVideoError(String error);

  /// No description provided for @noFiles.
  ///
  /// In en, this message translates to:
  /// **'No files'**
  String get noFiles;

  /// No description provided for @resourceFiles.
  ///
  /// In en, this message translates to:
  /// **'Resource Files'**
  String get resourceFiles;

  /// Short label for the resources tab on work details
  ///
  /// In en, this message translates to:
  /// **'Resources'**
  String get workResources;

  /// Tab listing preferred audio files in a work's resource section
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get workResourceAudio;

  /// Tab showing the images contained in a work's resource files
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get workResourceImages;

  /// No description provided for @resourceFilesTranslated.
  ///
  /// In en, this message translates to:
  /// **'Resource Files (translated {count} items)'**
  String resourceFilesTranslated(int count);

  /// No description provided for @translationOriginal.
  ///
  /// In en, this message translates to:
  /// **'Orig'**
  String get translationOriginal;

  /// No description provided for @translationTranslated.
  ///
  /// In en, this message translates to:
  /// **'Trans'**
  String get translationTranslated;

  /// No description provided for @copiedName.
  ///
  /// In en, this message translates to:
  /// **'Copied name: {title}'**
  String copiedName(String title);

  /// No description provided for @translationComplete.
  ///
  /// In en, this message translates to:
  /// **'Translation complete: {count} items'**
  String translationComplete(int count);

  /// No description provided for @noContentToTranslate.
  ///
  /// In en, this message translates to:
  /// **'No content to translate'**
  String get noContentToTranslate;

  /// No description provided for @preparingTranslation.
  ///
  /// In en, this message translates to:
  /// **'Preparing translation...'**
  String get preparingTranslation;

  /// No description provided for @translatingProgress.
  ///
  /// In en, this message translates to:
  /// **'Translating {current}/{total}'**
  String translatingProgress(int current, int total);

  /// No description provided for @nItems.
  ///
  /// In en, this message translates to:
  /// **'{count} items'**
  String nItems(int count);

  /// No description provided for @loadAsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Load as subtitle'**
  String get loadAsSubtitle;

  /// No description provided for @preview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get preview;

  /// No description provided for @openVideoFileError.
  ///
  /// In en, this message translates to:
  /// **'Error opening video file: {error}'**
  String openVideoFileError(String error);

  /// No description provided for @cannotOpenVideoFile.
  ///
  /// In en, this message translates to:
  /// **'Cannot open video file: {message}'**
  String cannotOpenVideoFile(String message);

  /// No description provided for @noFileTreeInfo.
  ///
  /// In en, this message translates to:
  /// **'No file tree information'**
  String get noFileTreeInfo;

  /// No description provided for @workFolderNotExist.
  ///
  /// In en, this message translates to:
  /// **'Work folder does not exist'**
  String get workFolderNotExist;

  /// No description provided for @cannotPlayAudioMissingId.
  ///
  /// In en, this message translates to:
  /// **'Cannot play audio: missing file ID'**
  String get cannotPlayAudioMissingId;

  /// No description provided for @audioFileNotExist.
  ///
  /// In en, this message translates to:
  /// **'Audio file does not exist'**
  String get audioFileNotExist;

  /// No description provided for @noPreviewableImages.
  ///
  /// In en, this message translates to:
  /// **'No previewable images found'**
  String get noPreviewableImages;

  /// No description provided for @cannotPreviewTextMissingId.
  ///
  /// In en, this message translates to:
  /// **'Cannot preview text: missing file ID'**
  String get cannotPreviewTextMissingId;

  /// No description provided for @cannotFindFilePath.
  ///
  /// In en, this message translates to:
  /// **'Cannot find file path'**
  String get cannotFindFilePath;

  /// No description provided for @fileNotExist.
  ///
  /// In en, this message translates to:
  /// **'File does not exist: {title}'**
  String fileNotExist(String title);

  /// No description provided for @cannotPreviewPdfMissingId.
  ///
  /// In en, this message translates to:
  /// **'Cannot preview PDF: missing file ID'**
  String get cannotPreviewPdfMissingId;

  /// No description provided for @videoFileNotExist.
  ///
  /// In en, this message translates to:
  /// **'Video file does not exist'**
  String get videoFileNotExist;

  /// No description provided for @localVideos.
  ///
  /// In en, this message translates to:
  /// **'Local videos'**
  String get localVideos;

  /// Action in the video menu that opens the system file picker.
  ///
  /// In en, this message translates to:
  /// **'Open local video'**
  String get openLocalVideo;

  /// Shown when the file picker fails or returns a file that cannot be opened as a local video.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file. Choose another video.'**
  String get openLocalVideoFailed;

  /// No description provided for @selectLocalVideoFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get selectLocalVideoFolder;

  /// No description provided for @changeLocalVideoFolder.
  ///
  /// In en, this message translates to:
  /// **'Change folder'**
  String get changeLocalVideoFolder;

  /// No description provided for @localVideoFolderFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the folder. Choose a folder again.'**
  String get localVideoFolderFailed;

  /// No description provided for @noLocalVideos.
  ///
  /// In en, this message translates to:
  /// **'No videos in this folder.'**
  String get noLocalVideos;

  /// No description provided for @cannotOpenVideo.
  ///
  /// In en, this message translates to:
  /// **'Cannot open video'**
  String get cannotOpenVideo;

  /// No description provided for @errorInfo.
  ///
  /// In en, this message translates to:
  /// **'Error: {message}'**
  String errorInfo(String message);

  /// No description provided for @installVideoPlayerApp.
  ///
  /// In en, this message translates to:
  /// **'Please install a video player app (e.g. VLC, MX Player)'**
  String get installVideoPlayerApp;

  /// No description provided for @filePathLabel.
  ///
  /// In en, this message translates to:
  /// **'File path:'**
  String get filePathLabel;

  /// No description provided for @noDownloadedFiles.
  ///
  /// In en, this message translates to:
  /// **'No downloaded files'**
  String get noDownloadedFiles;

  /// No description provided for @offlineFiles.
  ///
  /// In en, this message translates to:
  /// **'Offline Files'**
  String get offlineFiles;

  /// No description provided for @unsupportedFileType.
  ///
  /// In en, this message translates to:
  /// **'This file type is not supported: {title}'**
  String unsupportedFileType(String title);

  /// No description provided for @deleteFilePrompt.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this file?'**
  String get deleteFilePrompt;

  /// No description provided for @deletedItem.
  ///
  /// In en, this message translates to:
  /// **'Deleted: {title}'**
  String deletedItem(String title);

  /// No description provided for @selectAtLeastOneFile.
  ///
  /// In en, this message translates to:
  /// **'Please select at least one file'**
  String get selectAtLeastOneFile;

  /// No description provided for @addedNFilesToDownloadQueue.
  ///
  /// In en, this message translates to:
  /// **'Added {count} files to download queue'**
  String addedNFilesToDownloadQueue(int count);

  /// No description provided for @downloadedAndSelected.
  ///
  /// In en, this message translates to:
  /// **'Downloaded {downloaded} · Selected {selected}'**
  String downloadedAndSelected(int downloaded, int selected);

  /// No description provided for @downloadN.
  ///
  /// In en, this message translates to:
  /// **'Download ({count})'**
  String downloadN(int count);

  /// No description provided for @checkingDownloadedFiles.
  ///
  /// In en, this message translates to:
  /// **'Checking downloaded files...'**
  String get checkingDownloadedFiles;

  /// No description provided for @noDownloadableFiles.
  ///
  /// In en, this message translates to:
  /// **'No downloadable files'**
  String get noDownloadableFiles;

  /// No description provided for @selectFilesToDownload.
  ///
  /// In en, this message translates to:
  /// **'Select Files to Download'**
  String get selectFilesToDownload;

  /// No description provided for @downloadedNCount.
  ///
  /// In en, this message translates to:
  /// **'{count} downloaded'**
  String downloadedNCount(int count);

  /// No description provided for @selectedNCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String selectedNCount(int count);

  /// No description provided for @pleaseEnterServerAddress.
  ///
  /// In en, this message translates to:
  /// **'Please enter server address'**
  String get pleaseEnterServerAddress;

  /// No description provided for @pleaseEnterUsername.
  ///
  /// In en, this message translates to:
  /// **'Please enter username'**
  String get pleaseEnterUsername;

  /// No description provided for @pleaseEnterPassword.
  ///
  /// In en, this message translates to:
  /// **'Please enter password'**
  String get pleaseEnterPassword;

  /// No description provided for @notTestedYet.
  ///
  /// In en, this message translates to:
  /// **'Not tested yet'**
  String get notTestedYet;

  /// No description provided for @latencyResultDetail.
  ///
  /// In en, this message translates to:
  /// **'Latency {latency} ({status})'**
  String latencyResultDetail(String latency, String status);

  /// No description provided for @connectionFailedWithDetail.
  ///
  /// In en, this message translates to:
  /// **'Connection failed: {error}'**
  String connectionFailedWithDetail(String error);

  /// No description provided for @noAccountTapToRegister.
  ///
  /// In en, this message translates to:
  /// **'No account? Tap to register'**
  String get noAccountTapToRegister;

  /// No description provided for @haveAccountTapToLogin.
  ///
  /// In en, this message translates to:
  /// **'Have an account? Tap to login'**
  String get haveAccountTapToLogin;

  /// No description provided for @cannotDeleteActiveAccount.
  ///
  /// In en, this message translates to:
  /// **'Cannot delete the currently active account'**
  String get cannotDeleteActiveAccount;

  /// No description provided for @selectAccount.
  ///
  /// In en, this message translates to:
  /// **'Select Account'**
  String get selectAccount;

  /// No description provided for @noSavedAccounts.
  ///
  /// In en, this message translates to:
  /// **'No saved accounts'**
  String get noSavedAccounts;

  /// No description provided for @addAccountToGetStarted.
  ///
  /// In en, this message translates to:
  /// **'Add an account to get started'**
  String get addAccountToGetStarted;

  /// No description provided for @unknownHost.
  ///
  /// In en, this message translates to:
  /// **'Unknown host'**
  String get unknownHost;

  /// No description provided for @lastUsedTime.
  ///
  /// In en, this message translates to:
  /// **'Last used: {time}'**
  String lastUsedTime(String time);

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} days ago'**
  String daysAgo(int count);

  /// No description provided for @hoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} hours ago'**
  String hoursAgo(int count);

  /// No description provided for @minutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} minutes ago'**
  String minutesAgo(int count);

  /// No description provided for @justNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get justNow;

  /// No description provided for @confirmDelete.
  ///
  /// In en, this message translates to:
  /// **'Confirm Delete'**
  String get confirmDelete;

  /// No description provided for @deleteSelectedConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete {count} selected items?'**
  String deleteSelectedConfirm(int count);

  /// No description provided for @deletedNOfTotalItems.
  ///
  /// In en, this message translates to:
  /// **'Deleted {success}/{total} items'**
  String deletedNOfTotalItems(int success, int total);

  /// No description provided for @importingSubtitleFile.
  ///
  /// In en, this message translates to:
  /// **'Importing subtitle file...'**
  String get importingSubtitleFile;

  /// No description provided for @preparingImport.
  ///
  /// In en, this message translates to:
  /// **'Preparing import...'**
  String get preparingImport;

  /// No description provided for @preparingExtract.
  ///
  /// In en, this message translates to:
  /// **'Preparing to extract...'**
  String get preparingExtract;

  /// No description provided for @importSubtitleFile.
  ///
  /// In en, this message translates to:
  /// **'Import Subtitle File'**
  String get importSubtitleFile;

  /// No description provided for @supportedSubtitleFormats.
  ///
  /// In en, this message translates to:
  /// **'Supports .srt, .vtt, .lrc and other subtitle formats'**
  String get supportedSubtitleFormats;

  /// No description provided for @importFolder.
  ///
  /// In en, this message translates to:
  /// **'Import Folder'**
  String get importFolder;

  /// No description provided for @importFolderDesc.
  ///
  /// In en, this message translates to:
  /// **'Preserves folder structure, imports only subtitle files'**
  String get importFolderDesc;

  /// No description provided for @importArchive.
  ///
  /// In en, this message translates to:
  /// **'Import Archive'**
  String get importArchive;

  /// No description provided for @importArchiveDesc.
  ///
  /// In en, this message translates to:
  /// **'Supports password-free ZIP archives.\nFor batch import, compress them into one archive.'**
  String get importArchiveDesc;

  /// No description provided for @subtitleLibraryGuide.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Library Usage Guide'**
  String get subtitleLibraryGuide;

  /// No description provided for @subtitleLibraryFunction.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Library Function'**
  String get subtitleLibraryFunction;

  /// No description provided for @subtitleLibraryFunctionDesc.
  ///
  /// In en, this message translates to:
  /// **'Stores imported/saved subtitle files, supports auto/manual loading during playback'**
  String get subtitleLibraryFunctionDesc;

  /// No description provided for @subtitleAutoLoad.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Auto-load'**
  String get subtitleAutoLoad;

  /// No description provided for @subtitleAutoLoadDesc.
  ///
  /// In en, this message translates to:
  /// **'When playing audio, the system automatically searches for matching subtitles:'**
  String get subtitleAutoLoadDesc;

  /// No description provided for @smartCategoryAndMark.
  ///
  /// In en, this message translates to:
  /// **'Smart Categorization & Marking'**
  String get smartCategoryAndMark;

  /// No description provided for @open.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// No description provided for @moveTo.
  ///
  /// In en, this message translates to:
  /// **'Move to'**
  String get moveTo;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @newName.
  ///
  /// In en, this message translates to:
  /// **'New name'**
  String get newName;

  /// No description provided for @renameSuccess.
  ///
  /// In en, this message translates to:
  /// **'Rename successful'**
  String get renameSuccess;

  /// No description provided for @renameFailed.
  ///
  /// In en, this message translates to:
  /// **'Rename failed'**
  String get renameFailed;

  /// No description provided for @deleteItemConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{title}\"?'**
  String deleteItemConfirm(String title);

  /// No description provided for @deleteFolderContentsWarning.
  ///
  /// In en, this message translates to:
  /// **'This will delete all contents in the folder.'**
  String get deleteFolderContentsWarning;

  /// No description provided for @deleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Delete failed'**
  String get deleteFailed;

  /// No description provided for @subtitleLoaded.
  ///
  /// In en, this message translates to:
  /// **'Subtitle loaded: {title}'**
  String subtitleLoaded(String title);

  /// No description provided for @moveSuccess.
  ///
  /// In en, this message translates to:
  /// **'Move successful'**
  String get moveSuccess;

  /// No description provided for @moveFailed.
  ///
  /// In en, this message translates to:
  /// **'Move failed'**
  String get moveFailed;

  /// No description provided for @previewFailed.
  ///
  /// In en, this message translates to:
  /// **'Preview failed: {error}'**
  String previewFailed(String error);

  /// No description provided for @openFailed.
  ///
  /// In en, this message translates to:
  /// **'Open failed: {error}'**
  String openFailed(String error);

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @subtitleLibraryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Subtitle library is empty'**
  String get subtitleLibraryEmpty;

  /// No description provided for @tapToImportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tap the + button to import subtitles'**
  String get tapToImportSubtitle;

  /// No description provided for @importSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Import Subtitle'**
  String get importSubtitle;

  /// No description provided for @sampleSubtitleContent.
  ///
  /// In en, this message translates to:
  /// **'♪ Sample subtitle content ♪'**
  String get sampleSubtitleContent;

  /// No description provided for @presetStyles.
  ///
  /// In en, this message translates to:
  /// **'Preset Styles'**
  String get presetStyles;

  /// No description provided for @backgroundOpacity.
  ///
  /// In en, this message translates to:
  /// **'Background Opacity'**
  String get backgroundOpacity;

  /// No description provided for @colorSettings.
  ///
  /// In en, this message translates to:
  /// **'Color Settings'**
  String get colorSettings;

  /// No description provided for @shapeSettings.
  ///
  /// In en, this message translates to:
  /// **'Shape Settings'**
  String get shapeSettings;

  /// No description provided for @cornerRadius.
  ///
  /// In en, this message translates to:
  /// **'Corner Radius'**
  String get cornerRadius;

  /// No description provided for @horizontalPadding.
  ///
  /// In en, this message translates to:
  /// **'Horizontal Padding'**
  String get horizontalPadding;

  /// No description provided for @verticalPadding.
  ///
  /// In en, this message translates to:
  /// **'Vertical Padding'**
  String get verticalPadding;

  /// No description provided for @resetStyle.
  ///
  /// In en, this message translates to:
  /// **'Reset Style'**
  String get resetStyle;

  /// No description provided for @resetStyleConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to restore the default style?'**
  String get resetStyleConfirm;

  /// No description provided for @restoreDefaultStyle.
  ///
  /// In en, this message translates to:
  /// **'Restore Default Style'**
  String get restoreDefaultStyle;

  /// No description provided for @reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @noBlockedItemsOfType.
  ///
  /// In en, this message translates to:
  /// **'No blocked {type}'**
  String noBlockedItemsOfType(String type);

  /// No description provided for @unblockedItem.
  ///
  /// In en, this message translates to:
  /// **'Unblocked: {item}'**
  String unblockedItem(String item);

  /// No description provided for @addBlockedItem.
  ///
  /// In en, this message translates to:
  /// **'Add Blocked {type}'**
  String addBlockedItem(String type);

  /// No description provided for @blockedItemName.
  ///
  /// In en, this message translates to:
  /// **'{type} name'**
  String blockedItemName(String type);

  /// No description provided for @enterBlockedItemHint.
  ///
  /// In en, this message translates to:
  /// **'Enter {type} to block'**
  String enterBlockedItemHint(String type);

  /// No description provided for @blockedItemAdded.
  ///
  /// In en, this message translates to:
  /// **'Blocked: {item}'**
  String blockedItemAdded(String item);

  /// No description provided for @workCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Works: {count}'**
  String workCountLabel(int count);

  /// No description provided for @miniPlayer.
  ///
  /// In en, this message translates to:
  /// **'Mini Player'**
  String get miniPlayer;

  /// No description provided for @lineHeight.
  ///
  /// In en, this message translates to:
  /// **'Line Height'**
  String get lineHeight;

  /// No description provided for @portraitPlayerBelowCover.
  ///
  /// In en, this message translates to:
  /// **'Portrait Player (Below Cover)'**
  String get portraitPlayerBelowCover;

  /// No description provided for @fullscreenSubtitleMode.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen Subtitle (Portrait/Landscape)'**
  String get fullscreenSubtitleMode;

  /// No description provided for @activeSubtitleFontSize.
  ///
  /// In en, this message translates to:
  /// **'Active subtitle size'**
  String get activeSubtitleFontSize;

  /// No description provided for @inactiveSubtitleFontSize.
  ///
  /// In en, this message translates to:
  /// **'Inactive subtitle size'**
  String get inactiveSubtitleFontSize;

  /// No description provided for @restoreDefaultSettings.
  ///
  /// In en, this message translates to:
  /// **'Restore Default Settings'**
  String get restoreDefaultSettings;

  /// No description provided for @confirmRestoreDefaultSettings.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to restore the default settings?'**
  String get confirmRestoreDefaultSettings;

  /// No description provided for @guideInPrefix.
  ///
  /// In en, this message translates to:
  /// **'In '**
  String get guideInPrefix;

  /// No description provided for @guideParsedFolder.
  ///
  /// In en, this message translates to:
  /// **'<Parsed>'**
  String get guideParsedFolder;

  /// No description provided for @guideFindWorkDesc.
  ///
  /// In en, this message translates to:
  /// **' folder, find matching works\nSupported folder format: RJ123456'**
  String get guideFindWorkDesc;

  /// No description provided for @guideSavedFolder.
  ///
  /// In en, this message translates to:
  /// **'<Saved>'**
  String get guideSavedFolder;

  /// No description provided for @guideFindSubtitleDesc.
  ///
  /// In en, this message translates to:
  /// **' folder, find individual subtitle files'**
  String get guideFindSubtitleDesc;

  /// No description provided for @guideMatchRule.
  ///
  /// In en, this message translates to:
  /// **'Matching rule: subtitle filename matches audio filename (with or without audio extension)'**
  String get guideMatchRule;

  /// No description provided for @guideRecognizedWorkPrefix.
  ///
  /// In en, this message translates to:
  /// **'Recognized works get a green '**
  String get guideRecognizedWorkPrefix;

  /// No description provided for @guideTagSuffix.
  ///
  /// In en, this message translates to:
  /// **' tag, and audio file icons get a '**
  String get guideTagSuffix;

  /// No description provided for @guideSubtitleMatchSuffix.
  ///
  /// In en, this message translates to:
  /// **' mark, indicating subtitle library match'**
  String get guideSubtitleMatchSuffix;

  /// No description provided for @guideAutoRecognizeRJ.
  ///
  /// In en, this message translates to:
  /// **'Auto-recognize RJ format on import, categorize to <Parsed>'**
  String get guideAutoRecognizeRJ;

  /// No description provided for @guideAutoAddRJPrefix.
  ///
  /// In en, this message translates to:
  /// **'Pure numeric folders auto-add RJ prefix (e.g. 123456 → RJ123456)'**
  String get guideAutoAddRJPrefix;

  /// No description provided for @unknownFile.
  ///
  /// In en, this message translates to:
  /// **'Unknown file'**
  String get unknownFile;

  /// No description provided for @deleteWithCount.
  ///
  /// In en, this message translates to:
  /// **'Delete ({count})'**
  String deleteWithCount(int count);

  /// No description provided for @searchSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Search subtitles...'**
  String get searchSubtitles;

  /// No description provided for @nFilesWithSize.
  ///
  /// In en, this message translates to:
  /// **'{count} files • {size}'**
  String nFilesWithSize(int count, String size);

  /// No description provided for @rootDirectory.
  ///
  /// In en, this message translates to:
  /// **'Root'**
  String get rootDirectory;

  /// No description provided for @goToParent.
  ///
  /// In en, this message translates to:
  /// **'Go to parent'**
  String get goToParent;

  /// No description provided for @moveToTarget.
  ///
  /// In en, this message translates to:
  /// **'Move to: {name}'**
  String moveToTarget(String name);

  /// No description provided for @noSubfoldersHere.
  ///
  /// In en, this message translates to:
  /// **'No subfolders in this directory'**
  String get noSubfoldersHere;

  /// No description provided for @addedToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Added to playlist \"{name}\"'**
  String addedToPlaylist(String name);

  /// No description provided for @removedFromPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Removed from playlist \"{name}\"'**
  String removedFromPlaylist(String name);

  /// No description provided for @alreadyFavorited.
  ///
  /// In en, this message translates to:
  /// **'Favorited'**
  String get alreadyFavorited;

  /// No description provided for @loadImageFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load image\n{error}'**
  String loadImageFailedWithError(String error);

  /// No description provided for @noImageAvailable.
  ///
  /// In en, this message translates to:
  /// **'No image available'**
  String get noImageAvailable;

  /// No description provided for @storagePermissionRequiredForImage.
  ///
  /// In en, this message translates to:
  /// **'Storage permission required to save images'**
  String get storagePermissionRequiredForImage;

  /// No description provided for @savedToGallery.
  ///
  /// In en, this message translates to:
  /// **'Saved to gallery'**
  String get savedToGallery;

  /// No description provided for @saveCoverImage.
  ///
  /// In en, this message translates to:
  /// **'Save Cover Image'**
  String get saveCoverImage;

  /// No description provided for @savedToPath.
  ///
  /// In en, this message translates to:
  /// **'Saved to: {path}'**
  String savedToPath(String path);

  /// No description provided for @getStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to get status: {error}'**
  String getStatusFailed(String error);

  /// No description provided for @deleteRecord.
  ///
  /// In en, this message translates to:
  /// **'Delete Record'**
  String get deleteRecord;

  /// No description provided for @deletePlayRecordConfirm.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete the play record for \"{title}\"?'**
  String deletePlayRecordConfirm(String title);

  /// No description provided for @notPlayedYet.
  ///
  /// In en, this message translates to:
  /// **'Not played yet'**
  String get notPlayedYet;

  /// No description provided for @playbackFailed.
  ///
  /// In en, this message translates to:
  /// **'Playback failed: {error}'**
  String playbackFailed(String error);

  /// No description provided for @storagePermissionRequired.
  ///
  /// In en, this message translates to:
  /// **'Storage Permission Required'**
  String get storagePermissionRequired;

  /// No description provided for @storagePermissionForGalleryDesc.
  ///
  /// In en, this message translates to:
  /// **'Permission to access the photo gallery is required to save images. Please grant permission in settings.'**
  String get storagePermissionForGalleryDesc;

  /// No description provided for @goToSettings.
  ///
  /// In en, this message translates to:
  /// **'Go to Settings'**
  String get goToSettings;

  /// No description provided for @imageSavedToGallery.
  ///
  /// In en, this message translates to:
  /// **'Image saved to gallery'**
  String get imageSavedToGallery;

  /// No description provided for @imageSavedToPath.
  ///
  /// In en, this message translates to:
  /// **'Image saved to: {path}'**
  String imageSavedToPath(String path);

  /// No description provided for @pullDownForNextPage.
  ///
  /// In en, this message translates to:
  /// **'Pull down to go to next page'**
  String get pullDownForNextPage;

  /// No description provided for @releaseForNextPage.
  ///
  /// In en, this message translates to:
  /// **'Release to go to next page'**
  String get releaseForNextPage;

  /// No description provided for @jumpTo.
  ///
  /// In en, this message translates to:
  /// **'Jump'**
  String get jumpTo;

  /// No description provided for @goToPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Go to Page'**
  String get goToPageTitle;

  /// No description provided for @pageNumberRange.
  ///
  /// In en, this message translates to:
  /// **'Page (1-{max})'**
  String pageNumberRange(int max);

  /// No description provided for @enterPageNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter page number'**
  String get enterPageNumber;

  /// No description provided for @enterValidPageNumber.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid page number (1-{max})'**
  String enterValidPageNumber(int max);

  /// No description provided for @previousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get previousPage;

  /// No description provided for @nextPage.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get nextPage;

  /// No description provided for @localPdfNotExist.
  ///
  /// In en, this message translates to:
  /// **'Local PDF file does not exist'**
  String get localPdfNotExist;

  /// No description provided for @cannotOpenPdf.
  ///
  /// In en, this message translates to:
  /// **'Cannot open PDF file'**
  String get cannotOpenPdf;

  /// No description provided for @loadPdfFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load PDF: {error}'**
  String loadPdfFailed(String error);

  /// No description provided for @pdfPageOfTotal.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String pdfPageOfTotal(int current, int total);

  /// No description provided for @loadingPdf.
  ///
  /// In en, this message translates to:
  /// **'Loading PDF...'**
  String get loadingPdf;

  /// No description provided for @pdfPathInvalid.
  ///
  /// In en, this message translates to:
  /// **'PDF file path is invalid'**
  String get pdfPathInvalid;

  /// No description provided for @desktopPdfPreviewNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Desktop PDF preview is not yet supported'**
  String get desktopPdfPreviewNotSupported;

  /// No description provided for @openWithSystemApp.
  ///
  /// In en, this message translates to:
  /// **'Open with system default app'**
  String get openWithSystemApp;

  /// No description provided for @renderPdfFailed.
  ///
  /// In en, this message translates to:
  /// **'PDF rendering failed: {error}'**
  String renderPdfFailed(String error);

  /// No description provided for @ratingDetails.
  ///
  /// In en, this message translates to:
  /// **'Rating Details'**
  String get ratingDetails;

  /// No description provided for @selectSaveDirectory.
  ///
  /// In en, this message translates to:
  /// **'Select Save Directory'**
  String get selectSaveDirectory;

  /// No description provided for @noSubtitleContentToSave.
  ///
  /// In en, this message translates to:
  /// **'No subtitle content to save'**
  String get noSubtitleContentToSave;

  /// No description provided for @savedToSubtitleLibrary.
  ///
  /// In en, this message translates to:
  /// **'Saved to subtitle library'**
  String get savedToSubtitleLibrary;

  /// No description provided for @translatedLyricsNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Translation complete; shown only during current playback.'**
  String get translatedLyricsNotSaved;

  /// No description provided for @saveToLocal.
  ///
  /// In en, this message translates to:
  /// **'Save to Local'**
  String get saveToLocal;

  /// No description provided for @selectDirectoryToSaveFile.
  ///
  /// In en, this message translates to:
  /// **'Select directory to save file'**
  String get selectDirectoryToSaveFile;

  /// No description provided for @saveToSubtitleLibrary.
  ///
  /// In en, this message translates to:
  /// **'Save to Subtitle Library'**
  String get saveToSubtitleLibrary;

  /// No description provided for @saveToSubtitleLibraryDesc.
  ///
  /// In en, this message translates to:
  /// **'Save to the \"Saved\" folder in subtitle library'**
  String get saveToSubtitleLibraryDesc;

  /// No description provided for @saveToFile.
  ///
  /// In en, this message translates to:
  /// **'Save to file'**
  String get saveToFile;

  /// No description provided for @noContentToSave.
  ///
  /// In en, this message translates to:
  /// **'No content to save'**
  String get noContentToSave;

  /// No description provided for @fileSavedToPath.
  ///
  /// In en, this message translates to:
  /// **'File saved to: {path}'**
  String fileSavedToPath(String path);

  /// No description provided for @localFileNotExist.
  ///
  /// In en, this message translates to:
  /// **'Local file does not exist, please try reloading'**
  String get localFileNotExist;

  /// No description provided for @loadTextFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load text: {error}'**
  String loadTextFailed(String error);

  /// No description provided for @previewMode.
  ///
  /// In en, this message translates to:
  /// **'Preview Mode'**
  String get previewMode;

  /// No description provided for @editMode.
  ///
  /// In en, this message translates to:
  /// **'Edit Mode'**
  String get editMode;

  /// No description provided for @showOriginal.
  ///
  /// In en, this message translates to:
  /// **'Show Original'**
  String get showOriginal;

  /// No description provided for @translateContent.
  ///
  /// In en, this message translates to:
  /// **'Translate Content'**
  String get translateContent;

  /// No description provided for @editTextContentHint.
  ///
  /// In en, this message translates to:
  /// **'Edit text content...'**
  String get editTextContentHint;

  /// No description provided for @markButton.
  ///
  /// In en, this message translates to:
  /// **'Mark'**
  String get markButton;

  /// No description provided for @bookmarkRemoved.
  ///
  /// In en, this message translates to:
  /// **'Bookmark removed'**
  String get bookmarkRemoved;

  /// No description provided for @setProgressAndRating.
  ///
  /// In en, this message translates to:
  /// **'Set to: {progress}, rating: {rating} stars'**
  String setProgressAndRating(String progress, int rating);

  /// No description provided for @setProgressTo.
  ///
  /// In en, this message translates to:
  /// **'Set to: {progress}'**
  String setProgressTo(String progress);

  /// No description provided for @ratingSetTo.
  ///
  /// In en, this message translates to:
  /// **'Rating set to: {rating} stars'**
  String ratingSetTo(int rating);

  /// No description provided for @updated.
  ///
  /// In en, this message translates to:
  /// **'Updated'**
  String get updated;

  /// No description provided for @addTagFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to add tag: {error}'**
  String addTagFailed(String error);

  /// No description provided for @addWithCount.
  ///
  /// In en, this message translates to:
  /// **'Add ({count})'**
  String addWithCount(int count);

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @nStars.
  ///
  /// In en, this message translates to:
  /// **'{count} stars'**
  String nStars(int count);

  /// No description provided for @voteRemoved.
  ///
  /// In en, this message translates to:
  /// **'Vote removed'**
  String get voteRemoved;

  /// No description provided for @votedUp.
  ///
  /// In en, this message translates to:
  /// **'Voted up'**
  String get votedUp;

  /// No description provided for @votedDown.
  ///
  /// In en, this message translates to:
  /// **'Voted down'**
  String get votedDown;

  /// No description provided for @voteFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Vote failed: {error}'**
  String voteFailedWithError(String error);

  /// No description provided for @voteFor.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get voteFor;

  /// No description provided for @voteAgainst.
  ///
  /// In en, this message translates to:
  /// **'Against'**
  String get voteAgainst;

  /// No description provided for @voted.
  ///
  /// In en, this message translates to:
  /// **'Voted'**
  String get voted;

  /// No description provided for @tagBlockedWithName.
  ///
  /// In en, this message translates to:
  /// **'Tag blocked: {name}'**
  String tagBlockedWithName(String name);

  /// No description provided for @subtitleParseFailedUnsupportedFormat.
  ///
  /// In en, this message translates to:
  /// **'Parse failed, unsupported format'**
  String get subtitleParseFailedUnsupportedFormat;

  /// No description provided for @lyricPresetDynamic.
  ///
  /// In en, this message translates to:
  /// **'Dynamic'**
  String get lyricPresetDynamic;

  /// No description provided for @lyricPresetClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get lyricPresetClassic;

  /// No description provided for @lyricPresetModern.
  ///
  /// In en, this message translates to:
  /// **'Modern'**
  String get lyricPresetModern;

  /// No description provided for @lyricPresetMinimal.
  ///
  /// In en, this message translates to:
  /// **'Minimal'**
  String get lyricPresetMinimal;

  /// No description provided for @lyricPresetVibrant.
  ///
  /// In en, this message translates to:
  /// **'Vibrant'**
  String get lyricPresetVibrant;

  /// No description provided for @lyricPresetElegant.
  ///
  /// In en, this message translates to:
  /// **'Elegant'**
  String get lyricPresetElegant;

  /// No description provided for @lyricPresetDynamicDesc.
  ///
  /// In en, this message translates to:
  /// **'Follows system theme, auto color'**
  String get lyricPresetDynamicDesc;

  /// No description provided for @lyricPresetClassicDesc.
  ///
  /// In en, this message translates to:
  /// **'Black background, white text, classic'**
  String get lyricPresetClassicDesc;

  /// No description provided for @lyricPresetModernDesc.
  ///
  /// In en, this message translates to:
  /// **'Gradient background, stylish modern'**
  String get lyricPresetModernDesc;

  /// No description provided for @lyricPresetMinimalDesc.
  ///
  /// In en, this message translates to:
  /// **'Light transparent, simple and elegant'**
  String get lyricPresetMinimalDesc;

  /// No description provided for @lyricPresetVibrantDesc.
  ///
  /// In en, this message translates to:
  /// **'Vivid colors, full of energy'**
  String get lyricPresetVibrantDesc;

  /// No description provided for @lyricPresetElegantDesc.
  ///
  /// In en, this message translates to:
  /// **'Deep blue, refined elegance'**
  String get lyricPresetElegantDesc;

  /// No description provided for @floatingLyricLoading.
  ///
  /// In en, this message translates to:
  /// **'♪ Loading subtitle ♪'**
  String get floatingLyricLoading;

  /// No description provided for @subtitleFileNotExist.
  ///
  /// In en, this message translates to:
  /// **'File does not exist'**
  String get subtitleFileNotExist;

  /// No description provided for @subtitleMissingInfo.
  ///
  /// In en, this message translates to:
  /// **'Missing required info'**
  String get subtitleMissingInfo;

  /// No description provided for @privacyDefaultTitle.
  ///
  /// In en, this message translates to:
  /// **'Playing Audio'**
  String get privacyDefaultTitle;

  /// No description provided for @offlineModeStartup.
  ///
  /// In en, this message translates to:
  /// **'Network connection failed, starting in offline mode'**
  String get offlineModeStartup;

  /// No description provided for @playlistInfoNotLoaded.
  ///
  /// In en, this message translates to:
  /// **'Playlist info not loaded'**
  String get playlistInfoNotLoaded;

  /// No description provided for @encodingUnrecognized.
  ///
  /// In en, this message translates to:
  /// **'File encoding unrecognized, cannot display content correctly'**
  String get encodingUnrecognized;

  /// No description provided for @editPlaylistFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to edit playlist: {error}'**
  String editPlaylistFailed(String error);

  /// No description provided for @unsupportedFileTypeWithTitle.
  ///
  /// In en, this message translates to:
  /// **'Cannot open this file type: {title}'**
  String unsupportedFileTypeWithTitle(String title);

  /// No description provided for @settingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Settings saved'**
  String get settingsSaved;

  /// No description provided for @restoredToDefault.
  ///
  /// In en, this message translates to:
  /// **'Restored to default settings'**
  String get restoredToDefault;

  /// No description provided for @restoreDefault.
  ///
  /// In en, this message translates to:
  /// **'Restore Default'**
  String get restoreDefault;

  /// No description provided for @saveSettings.
  ///
  /// In en, this message translates to:
  /// **'Save Settings'**
  String get saveSettings;

  /// No description provided for @addAtLeastOneSearchCondition.
  ///
  /// In en, this message translates to:
  /// **'Please add at least one search condition'**
  String get addAtLeastOneSearchCondition;

  /// No description provided for @privacyModeSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode Settings'**
  String get privacyModeSettingsTitle;

  /// No description provided for @whatIsPrivacyMode.
  ///
  /// In en, this message translates to:
  /// **'What is Privacy Mode?'**
  String get whatIsPrivacyMode;

  /// No description provided for @privacyModeDescription.
  ///
  /// In en, this message translates to:
  /// **'When enabled, playback information displayed in system notifications, lock screen, etc. will be blurred to protect your privacy.'**
  String get privacyModeDescription;

  /// No description provided for @enablePrivacyMode.
  ///
  /// In en, this message translates to:
  /// **'Enable Privacy Mode'**
  String get enablePrivacyMode;

  /// No description provided for @privacyModeEnabledSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enabled - Playback info will be hidden'**
  String get privacyModeEnabledSubtitle;

  /// No description provided for @privacyModeDisabledSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Disabled - Playback info displayed normally'**
  String get privacyModeDisabledSubtitle;

  /// No description provided for @blurOptions.
  ///
  /// In en, this message translates to:
  /// **'Blur Options'**
  String get blurOptions;

  /// No description provided for @blurNotificationCover.
  ///
  /// In en, this message translates to:
  /// **'Blur Notification Cover'**
  String get blurNotificationCover;

  /// No description provided for @blurNotificationCoverSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Apply blur to cover art in system notifications, lock screen, or control center'**
  String get blurNotificationCoverSubtitle;

  /// No description provided for @blurInAppCover.
  ///
  /// In en, this message translates to:
  /// **'Blur In-App Cover'**
  String get blurInAppCover;

  /// No description provided for @blurInAppCoverSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Blur cover art in player, lists, and other screens'**
  String get blurInAppCoverSubtitle;

  /// No description provided for @replaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace Title'**
  String get replaceTitle;

  /// No description provided for @replaceTitleSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Replace real title with a custom title'**
  String get replaceTitleSubtitle;

  /// No description provided for @replaceTitleContent.
  ///
  /// In en, this message translates to:
  /// **'Replacement Title Content'**
  String get replaceTitleContent;

  /// No description provided for @setReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Set Replacement Title'**
  String get setReplaceTitle;

  /// No description provided for @enterDisplayTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter the title to display'**
  String get enterDisplayTitle;

  /// No description provided for @replaceTitleSaved.
  ///
  /// In en, this message translates to:
  /// **'Replacement title saved'**
  String get replaceTitleSaved;

  /// No description provided for @effectExample.
  ///
  /// In en, this message translates to:
  /// **'Example'**
  String get effectExample;

  /// No description provided for @downloadPathSettings.
  ///
  /// In en, this message translates to:
  /// **'Download Path Settings'**
  String get downloadPathSettings;

  /// No description provided for @loadPathFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load path: {error}'**
  String loadPathFailedWithError(String error);

  /// No description provided for @platformNotSupportCustomPath.
  ///
  /// In en, this message translates to:
  /// **'Custom download path is not supported on this platform'**
  String get platformNotSupportCustomPath;

  /// No description provided for @activeDownloadsWarning.
  ///
  /// In en, this message translates to:
  /// **'{count} download tasks are active. Pause them or wait for them to finish before changing the path.'**
  String activeDownloadsWarning(int count);

  /// No description provided for @setPathFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Failed to set path: {error}'**
  String setPathFailedWithError(String error);

  /// No description provided for @confirmMigrateFiles.
  ///
  /// In en, this message translates to:
  /// **'Confirm File Migration'**
  String get confirmMigrateFiles;

  /// No description provided for @migrateFilesToNewDir.
  ///
  /// In en, this message translates to:
  /// **'Existing downloads and the subtitle library will move to this folder.'**
  String get migrateFilesToNewDir;

  /// No description provided for @migrationMayTakeTime.
  ///
  /// In en, this message translates to:
  /// **'This operation may take some time depending on the number and size of files.'**
  String get migrationMayTakeTime;

  /// No description provided for @confirmMigrate.
  ///
  /// In en, this message translates to:
  /// **'Confirm Migration'**
  String get confirmMigrate;

  /// No description provided for @restoreDefaultPath.
  ///
  /// In en, this message translates to:
  /// **'Restore Default Path'**
  String get restoreDefaultPath;

  /// No description provided for @restoreDefaultPathConfirm.
  ///
  /// In en, this message translates to:
  /// **'Restoring the default path moves existing downloads and the subtitle library to the default folder.'**
  String get restoreDefaultPathConfirm;

  /// No description provided for @defaultPathRestored.
  ///
  /// In en, this message translates to:
  /// **'Default path restored'**
  String get defaultPathRestored;

  /// No description provided for @resetPathFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Failed to restore default path: {error}'**
  String resetPathFailedWithError(String error);

  /// No description provided for @migratingFiles.
  ///
  /// In en, this message translates to:
  /// **'Migrating files...'**
  String get migratingFiles;

  /// No description provided for @doNotCloseApp.
  ///
  /// In en, this message translates to:
  /// **'Please do not close the app'**
  String get doNotCloseApp;

  /// No description provided for @currentDownloadPath.
  ///
  /// In en, this message translates to:
  /// **'Current Download Path'**
  String get currentDownloadPath;

  /// No description provided for @customPath.
  ///
  /// In en, this message translates to:
  /// **'Custom Path'**
  String get customPath;

  /// No description provided for @defaultPath.
  ///
  /// In en, this message translates to:
  /// **'Default Path'**
  String get defaultPath;

  /// No description provided for @changeCustomPath.
  ///
  /// In en, this message translates to:
  /// **'Change Custom Path'**
  String get changeCustomPath;

  /// No description provided for @setCustomPath.
  ///
  /// In en, this message translates to:
  /// **'Set Custom Path'**
  String get setCustomPath;

  /// iOS button to move app downloads into the app's Downloads folder in the Files app.
  ///
  /// In en, this message translates to:
  /// **'Save Downloads in Files'**
  String get saveDownloadsInFilesApp;

  /// No description provided for @usageInstructions.
  ///
  /// In en, this message translates to:
  /// **'Usage Instructions'**
  String get usageInstructions;

  /// No description provided for @downloadPathUsageDesc.
  ///
  /// In en, this message translates to:
  /// **'Audio, comics, and videos use separate folders under the download path. Changing the path or restoring the default moves existing downloads and the subtitle library. The destination needs enough free space.'**
  String get downloadPathUsageDesc;

  /// No description provided for @llmTranslationSettings.
  ///
  /// In en, this message translates to:
  /// **'LLM Translation Settings'**
  String get llmTranslationSettings;

  /// No description provided for @apiEndpointUrl.
  ///
  /// In en, this message translates to:
  /// **'API Endpoint URL'**
  String get apiEndpointUrl;

  /// No description provided for @openaiCompatibleEndpoint.
  ///
  /// In en, this message translates to:
  /// **'OpenAI-compatible endpoint URL'**
  String get openaiCompatibleEndpoint;

  /// No description provided for @pleaseEnterApiUrl.
  ///
  /// In en, this message translates to:
  /// **'Please enter API endpoint URL'**
  String get pleaseEnterApiUrl;

  /// No description provided for @pleaseEnterValidUrl.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid URL'**
  String get pleaseEnterValidUrl;

  /// No description provided for @pleaseEnterApiKey.
  ///
  /// In en, this message translates to:
  /// **'Please enter API Key'**
  String get pleaseEnterApiKey;

  /// No description provided for @modelName.
  ///
  /// In en, this message translates to:
  /// **'Model Name'**
  String get modelName;

  /// No description provided for @pleaseEnterModelName.
  ///
  /// In en, this message translates to:
  /// **'Please enter model name'**
  String get pleaseEnterModelName;

  /// No description provided for @concurrencyCount.
  ///
  /// In en, this message translates to:
  /// **'Concurrency'**
  String get concurrencyCount;

  /// No description provided for @concurrencyDescription.
  ///
  /// In en, this message translates to:
  /// **'Number of concurrent translation requests, recommended 3-5'**
  String get concurrencyDescription;

  /// No description provided for @promptSection.
  ///
  /// In en, this message translates to:
  /// **'Prompt'**
  String get promptSection;

  /// No description provided for @promptDescription.
  ///
  /// In en, this message translates to:
  /// **'Since the system uses chunked translation, please ensure the prompt clearly instructs to output only translation results without any explanation.'**
  String get promptDescription;

  /// No description provided for @enterSystemPrompt.
  ///
  /// In en, this message translates to:
  /// **'Enter system prompt...'**
  String get enterSystemPrompt;

  /// No description provided for @pleaseEnterPrompt.
  ///
  /// In en, this message translates to:
  /// **'Please enter a prompt'**
  String get pleaseEnterPrompt;

  /// No description provided for @restoreDefaultPrompt.
  ///
  /// In en, this message translates to:
  /// **'Restore Default Prompt'**
  String get restoreDefaultPrompt;

  /// No description provided for @confirmRestoreButtonOrder.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to restore the default button order?'**
  String get confirmRestoreButtonOrder;

  /// No description provided for @buttonDisplayRules.
  ///
  /// In en, this message translates to:
  /// **'Button Display Rules'**
  String get buttonDisplayRules;

  /// No description provided for @buttonDisplayRulesDesc.
  ///
  /// In en, this message translates to:
  /// **'• The first {maxVisible} buttons will be shown at the bottom of the player\n• The remaining buttons will be in the \"More\" menu'**
  String buttonDisplayRulesDesc(int maxVisible);

  /// No description provided for @shownInPlayer.
  ///
  /// In en, this message translates to:
  /// **'Shown in player'**
  String get shownInPlayer;

  /// No description provided for @shownInMoreMenu.
  ///
  /// In en, this message translates to:
  /// **'Shown in More menu'**
  String get shownInMoreMenu;

  /// No description provided for @audioFormatPriority.
  ///
  /// In en, this message translates to:
  /// **'Audio format priority'**
  String get audioFormatPriority;

  /// No description provided for @confirmRestoreAudioFormat.
  ///
  /// In en, this message translates to:
  /// **'Reset all audio preferences to their defaults?'**
  String get confirmRestoreAudioFormat;

  /// No description provided for @priorityDescription.
  ///
  /// In en, this message translates to:
  /// **'Priority Description'**
  String get priorityDescription;

  /// No description provided for @audioFormatPriorityDesc.
  ///
  /// In en, this message translates to:
  /// **'Drag formats into your preferred order. The player uses the highest-ranked format available for your subtitle and sound preferences.'**
  String get audioFormatPriorityDesc;

  /// Subtitle language preference used when the player chooses its default audio variants.
  ///
  /// In en, this message translates to:
  /// **'Subtitle language'**
  String get audioSubtitleLanguage;

  /// Whether the default audio variants should include sound effects.
  ///
  /// In en, this message translates to:
  /// **'Sound effects'**
  String get audioSoundEffects;

  /// Whether the default audio variants should include ejaculation sounds.
  ///
  /// In en, this message translates to:
  /// **'Ejaculation sound'**
  String get audioEjaculationSound;

  /// Subtitle language option in audio preferences.
  ///
  /// In en, this message translates to:
  /// **'Simplified Chinese'**
  String get audioSubtitleSimplifiedChinese;

  /// Subtitle language option in audio preferences.
  ///
  /// In en, this message translates to:
  /// **'Traditional Chinese'**
  String get audioSubtitleTraditionalChinese;

  /// Subtitle language option for subtitles outside the supported Chinese variants.
  ///
  /// In en, this message translates to:
  /// **'Other language'**
  String get audioSubtitleOtherLanguage;

  /// Subtitle language option for audio without subtitles.
  ///
  /// In en, this message translates to:
  /// **'No subtitles'**
  String get audioSubtitleNone;

  /// Option indicating that the audio contains the selected sound type.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get audioPresent;

  /// Option indicating that the audio does not contain the selected sound type.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get audioAbsent;

  /// Audio format label for formats not listed by name.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get audioFormatOther;

  /// Tooltip for the player's audio filter button.
  ///
  /// In en, this message translates to:
  /// **'Filter audio'**
  String get audioFilter;

  /// Title of the player's audio filtering sheet.
  ///
  /// In en, this message translates to:
  /// **'Filter audio'**
  String get audioFilterTitle;

  /// Audio format filter heading in the player's filter sheet.
  ///
  /// In en, this message translates to:
  /// **'Audio format'**
  String get audioFormatLabel;

  /// Search field label in the player's audio filter sheet.
  ///
  /// In en, this message translates to:
  /// **'File or folder keyword'**
  String get audioFilterKeyword;

  /// Toggle for including audio variants whose attributes could not be identified.
  ///
  /// In en, this message translates to:
  /// **'Include unknown items'**
  String get audioIncludeUnknown;

  /// Helper text for the include-unknown audio preference.
  ///
  /// In en, this message translates to:
  /// **'Include variants when their subtitle or sound attributes cannot be identified.'**
  String get audioIncludeUnknownDescription;

  /// Toggle in the player's temporary filter sheet to show every audio combination.
  ///
  /// In en, this message translates to:
  /// **'Show all combinations'**
  String get audioShowAllCombinations;

  /// Apply the temporary audio filters selected in the player's filter sheet.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get audioFilterApply;

  /// Empty state shown when the selected audio filters match no files.
  ///
  /// In en, this message translates to:
  /// **'No files match these filters'**
  String get audioNoMatches;

  /// Count of audio files shown in the player.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} audio file} other{{count} audio files}}'**
  String audioFileCount(int count);

  /// Count of files in the player's best available audio combination.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Best available combination · {count} file} other{Best available combination · {count} files}}'**
  String audioBestCombinationCount(int count);

  /// No description provided for @ratingInfo.
  ///
  /// In en, this message translates to:
  /// **'Rating Info'**
  String get ratingInfo;

  /// No description provided for @showRatingAndReviewCount.
  ///
  /// In en, this message translates to:
  /// **'Show work rating and review count'**
  String get showRatingAndReviewCount;

  /// No description provided for @priceInfo.
  ///
  /// In en, this message translates to:
  /// **'Price Info'**
  String get priceInfo;

  /// No description provided for @showWorkPrice.
  ///
  /// In en, this message translates to:
  /// **'Show work price'**
  String get showWorkPrice;

  /// No description provided for @durationInfo.
  ///
  /// In en, this message translates to:
  /// **'Duration Info'**
  String get durationInfo;

  /// No description provided for @showWorkDuration.
  ///
  /// In en, this message translates to:
  /// **'Show work duration'**
  String get showWorkDuration;

  /// No description provided for @showWorkTotalDuration.
  ///
  /// In en, this message translates to:
  /// **'Show total work duration'**
  String get showWorkTotalDuration;

  /// No description provided for @salesInfo.
  ///
  /// In en, this message translates to:
  /// **'Sales Info'**
  String get salesInfo;

  /// No description provided for @showWorkSalesCount.
  ///
  /// In en, this message translates to:
  /// **'Show work sales count'**
  String get showWorkSalesCount;

  /// No description provided for @externalLinkInfo.
  ///
  /// In en, this message translates to:
  /// **'External Links'**
  String get externalLinkInfo;

  /// No description provided for @showExternalLinks.
  ///
  /// In en, this message translates to:
  /// **'Show external links such as DLsite, official website, etc.'**
  String get showExternalLinks;

  /// No description provided for @releaseDateInfo.
  ///
  /// In en, this message translates to:
  /// **'Release Date'**
  String get releaseDateInfo;

  /// No description provided for @showWorkReleaseDate.
  ///
  /// In en, this message translates to:
  /// **'Show work release date'**
  String get showWorkReleaseDate;

  /// No description provided for @translateButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Translate Button'**
  String get translateButtonLabel;

  /// No description provided for @showTranslateButton.
  ///
  /// In en, this message translates to:
  /// **'Show translate button for work title'**
  String get showTranslateButton;

  /// No description provided for @subtitleTagLabel.
  ///
  /// In en, this message translates to:
  /// **'Subtitle Tag'**
  String get subtitleTagLabel;

  /// No description provided for @showSubtitleTagOnCover.
  ///
  /// In en, this message translates to:
  /// **'Show subtitle tag on cover image'**
  String get showSubtitleTagOnCover;

  /// No description provided for @showAgeRatingOnDetail.
  ///
  /// In en, this message translates to:
  /// **'Show age rating on work detail page'**
  String get showAgeRatingOnDetail;

  /// No description provided for @recommendationsLabel.
  ///
  /// In en, this message translates to:
  /// **'Related Recommendations'**
  String get recommendationsLabel;

  /// No description provided for @showRecommendations.
  ///
  /// In en, this message translates to:
  /// **'Show related recommendations on work detail page'**
  String get showRecommendations;

  /// No description provided for @circleInfo.
  ///
  /// In en, this message translates to:
  /// **'Circle Info'**
  String get circleInfo;

  /// No description provided for @showWorkCircle.
  ///
  /// In en, this message translates to:
  /// **'Show work\'s circle'**
  String get showWorkCircle;

  /// No description provided for @showSubtitleTagOnCard.
  ///
  /// In en, this message translates to:
  /// **'Show subtitle tag on work card'**
  String get showSubtitleTagOnCard;

  /// No description provided for @showAgeRatingOnCard.
  ///
  /// In en, this message translates to:
  /// **'Show age rating on work card'**
  String get showAgeRatingOnCard;

  /// Setting title for showing user-added audio work tags on cards.
  ///
  /// In en, this message translates to:
  /// **'User-added Tags'**
  String get userAddedTagsLabel;

  /// Setting subtitle for showing user-added audio work tags on cards.
  ///
  /// In en, this message translates to:
  /// **'Show user-added tags on work cards'**
  String get showUserAddedTagsOnCard;

  /// No description provided for @showOnlineMarks.
  ///
  /// In en, this message translates to:
  /// **'Show online marked works'**
  String get showOnlineMarks;

  /// No description provided for @cannotBeDisabled.
  ///
  /// In en, this message translates to:
  /// **'Cannot be disabled'**
  String get cannotBeDisabled;

  /// No description provided for @showPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Show created playlists'**
  String get showPlaylists;

  /// No description provided for @showSubtitleLibrary.
  ///
  /// In en, this message translates to:
  /// **'Show subtitle library management'**
  String get showSubtitleLibrary;

  /// No description provided for @playlistPrivacyPrivateDesc.
  ///
  /// In en, this message translates to:
  /// **'Only you can view'**
  String get playlistPrivacyPrivateDesc;

  /// No description provided for @playlistPrivacyUnlistedDesc.
  ///
  /// In en, this message translates to:
  /// **'Only people with the link can view'**
  String get playlistPrivacyUnlistedDesc;

  /// No description provided for @playlistPrivacyPublicDesc.
  ///
  /// In en, this message translates to:
  /// **'Anyone can view'**
  String get playlistPrivacyPublicDesc;

  /// No description provided for @clearTranslationCache.
  ///
  /// In en, this message translates to:
  /// **'Clear Translation Cache'**
  String get clearTranslationCache;

  /// No description provided for @translationCacheCleared.
  ///
  /// In en, this message translates to:
  /// **'Translation cache cleared'**
  String get translationCacheCleared;

  /// No description provided for @platformHintAndroid.
  ///
  /// In en, this message translates to:
  /// **'Android: System file picker will be used, storage permission may be required'**
  String get platformHintAndroid;

  /// No description provided for @platformHintWindows.
  ///
  /// In en, this message translates to:
  /// **'Windows: Any accessible directory can be selected'**
  String get platformHintWindows;

  /// No description provided for @platformHintMacOS.
  ///
  /// In en, this message translates to:
  /// **'macOS: Any accessible directory can be selected'**
  String get platformHintMacOS;

  /// No description provided for @platformHintLinux.
  ///
  /// In en, this message translates to:
  /// **'Linux: Any accessible directory can be selected'**
  String get platformHintLinux;

  /// No description provided for @platformHintDefault.
  ///
  /// In en, this message translates to:
  /// **'Select a directory to save downloaded files'**
  String get platformHintDefault;

  /// No description provided for @subtitleFolderParsed.
  ///
  /// In en, this message translates to:
  /// **'Parsed'**
  String get subtitleFolderParsed;

  /// No description provided for @subtitleFolderSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get subtitleFolderSaved;

  /// No description provided for @subtitleFolderUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown Works'**
  String get subtitleFolderUnknown;

  /// No description provided for @sortDownloadDate.
  ///
  /// In en, this message translates to:
  /// **'Download Date'**
  String get sortDownloadDate;

  /// No description provided for @sortWorkId.
  ///
  /// In en, this message translates to:
  /// **'ID'**
  String get sortWorkId;

  /// No description provided for @searchDownloads.
  ///
  /// In en, this message translates to:
  /// **'Search downloaded works...'**
  String get searchDownloads;

  /// No description provided for @logTitle.
  ///
  /// In en, this message translates to:
  /// **'App Logs'**
  String get logTitle;

  /// No description provided for @logSubtitle.
  ///
  /// In en, this message translates to:
  /// **'View and export app logs'**
  String get logSubtitle;

  /// No description provided for @logSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search logs...'**
  String get logSearchHint;

  /// No description provided for @logFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get logFilterAll;

  /// No description provided for @logCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy Logs'**
  String get logCopy;

  /// No description provided for @logExport.
  ///
  /// In en, this message translates to:
  /// **'Export Log File'**
  String get logExport;

  /// No description provided for @logClear.
  ///
  /// In en, this message translates to:
  /// **'Clear Logs'**
  String get logClear;

  /// No description provided for @logCopied.
  ///
  /// In en, this message translates to:
  /// **'Logs copied to clipboard'**
  String get logCopied;

  /// No description provided for @logExported.
  ///
  /// In en, this message translates to:
  /// **'Logs exported to {path}'**
  String logExported(String path);

  /// No description provided for @logCount.
  ///
  /// In en, this message translates to:
  /// **'{count} entries'**
  String logCount(int count);

  /// No description provided for @logAutoScroll.
  ///
  /// In en, this message translates to:
  /// **'Auto scroll'**
  String get logAutoScroll;

  /// No description provided for @logEmpty.
  ///
  /// In en, this message translates to:
  /// **'No logs yet'**
  String get logEmpty;

  /// No description provided for @proxySettingsOptional.
  ///
  /// In en, this message translates to:
  /// **'Proxy'**
  String get proxySettingsOptional;

  /// No description provided for @loginAdvancedSettings.
  ///
  /// In en, this message translates to:
  /// **'Advanced settings'**
  String get loginAdvancedSettings;

  /// No description provided for @proxyEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled: {address}'**
  String proxyEnabled(String address);

  /// No description provided for @proxyAddressNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set (direct connection)'**
  String get proxyAddressNotSet;

  /// No description provided for @proxyHttpDescription.
  ///
  /// In en, this message translates to:
  /// **'Connect through an HTTP proxy'**
  String get proxyHttpDescription;

  /// No description provided for @useProxy.
  ///
  /// In en, this message translates to:
  /// **'Use proxy'**
  String get useProxy;

  /// No description provided for @proxyAddress.
  ///
  /// In en, this message translates to:
  /// **'Proxy address'**
  String get proxyAddress;

  /// No description provided for @proxyAddressFormat.
  ///
  /// In en, this message translates to:
  /// **'Format: host:port, for example 127.0.0.1:7890'**
  String get proxyAddressFormat;

  /// No description provided for @applyProxyAddress.
  ///
  /// In en, this message translates to:
  /// **'Apply proxy address'**
  String get applyProxyAddress;

  /// No description provided for @invalidProxyAddress.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid HTTP proxy address and port'**
  String get invalidProxyAddress;

  /// No description provided for @proxyModeDirect.
  ///
  /// In en, this message translates to:
  /// **'Direct'**
  String get proxyModeDirect;

  /// No description provided for @proxyModeSystem.
  ///
  /// In en, this message translates to:
  /// **'System proxy'**
  String get proxyModeSystem;

  /// No description provided for @proxyModeManual.
  ///
  /// In en, this message translates to:
  /// **'Manual proxy'**
  String get proxyModeManual;

  /// No description provided for @proxyModeDirectDescription.
  ///
  /// In en, this message translates to:
  /// **'Connect without a proxy'**
  String get proxyModeDirectDescription;

  /// No description provided for @proxyModeSystemDescription.
  ///
  /// In en, this message translates to:
  /// **'Use the operating system proxy settings'**
  String get proxyModeSystemDescription;

  /// No description provided for @proxyModeManualDescription.
  ///
  /// In en, this message translates to:
  /// **'Use the HTTP proxy configured below'**
  String get proxyModeManualDescription;

  /// No description provided for @playlistDisplayFormat.
  ///
  /// In en, this message translates to:
  /// **'Playlist layout'**
  String get playlistDisplayFormat;

  /// No description provided for @playlistDisplayFormatMasonry.
  ///
  /// In en, this message translates to:
  /// **'Masonry'**
  String get playlistDisplayFormatMasonry;

  /// No description provided for @playlistDisplayFormatList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get playlistDisplayFormatList;

  /// No description provided for @playerSubtitleSelection.
  ///
  /// In en, this message translates to:
  /// **'Select subtitles'**
  String get playerSubtitleSelection;

  /// No description provided for @playerSubtitleSourceWork.
  ///
  /// In en, this message translates to:
  /// **'Work files'**
  String get playerSubtitleSourceWork;

  /// No description provided for @playerSubtitleSourceLibrary.
  ///
  /// In en, this message translates to:
  /// **'Subtitle library'**
  String get playerSubtitleSourceLibrary;

  /// No description provided for @playerSubtitleShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all subtitles for this work'**
  String get playerSubtitleShowAll;

  /// No description provided for @playerSubtitleShowMatches.
  ///
  /// In en, this message translates to:
  /// **'Show matching subtitles only'**
  String get playerSubtitleShowMatches;

  /// No description provided for @playerSubtitleNoCandidates.
  ///
  /// In en, this message translates to:
  /// **'No subtitles are available for this work'**
  String get playerSubtitleNoCandidates;

  /// No description provided for @playerSubtitleMayNotMatch.
  ///
  /// In en, this message translates to:
  /// **'This subtitle may not match the current audio'**
  String get playerSubtitleMayNotMatch;

  /// No description provided for @playerLyricViewSettings.
  ///
  /// In en, this message translates to:
  /// **'Subtitle view settings'**
  String get playerLyricViewSettings;

  /// No description provided for @searchInScope.
  ///
  /// In en, this message translates to:
  /// **'Search in {scope}'**
  String searchInScope(String scope);

  /// No description provided for @scopedSearchInProgress.
  ///
  /// In en, this message translates to:
  /// **'Searching this collection…'**
  String get scopedSearchInProgress;

  /// No description provided for @scopedSearchSourceFailure.
  ///
  /// In en, this message translates to:
  /// **'Some items could not be loaded. Results may be incomplete.'**
  String get scopedSearchSourceFailure;

  /// No description provided for @scopedSearchPartialFailure.
  ///
  /// In en, this message translates to:
  /// **'Could not check {count} item(s). Results may be incomplete.'**
  String scopedSearchPartialFailure(int count);

  /// No description provided for @scopedSearchResultCount.
  ///
  /// In en, this message translates to:
  /// **'{count} works'**
  String scopedSearchResultCount(int count);

  /// No description provided for @scopedSearchNoResults.
  ///
  /// In en, this message translates to:
  /// **'No matching works.'**
  String get scopedSearchNoResults;

  /// No description provided for @scopedSearchUnresolved.
  ///
  /// In en, this message translates to:
  /// **'Search finished, but {count} item(s) could not be checked.'**
  String scopedSearchUnresolved(int count);

  /// No description provided for @scopedSearchPlaylistMembership.
  ///
  /// In en, this message translates to:
  /// **'In playlists: {playlists}'**
  String scopedSearchPlaylistMembership(String playlists);

  /// No description provided for @downloadedFilesAndSize.
  ///
  /// In en, this message translates to:
  /// **'{count} downloaded file(s) · {size}'**
  String downloadedFilesAndSize(int count, String size);

  /// No description provided for @navComics.
  ///
  /// In en, this message translates to:
  /// **'Comics'**
  String get navComics;

  /// No description provided for @audioSettings.
  ///
  /// In en, this message translates to:
  /// **'Audio settings'**
  String get audioSettings;

  /// No description provided for @comicSettings.
  ///
  /// In en, this message translates to:
  /// **'Comic settings'**
  String get comicSettings;

  /// No description provided for @comicFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get comicFavorites;

  /// No description provided for @comicLocalFavorites.
  ///
  /// In en, this message translates to:
  /// **'Local favorites'**
  String get comicLocalFavorites;

  /// No description provided for @comicOnlineFavorites.
  ///
  /// In en, this message translates to:
  /// **'Online favorites'**
  String get comicOnlineFavorites;

  /// No description provided for @comicSources.
  ///
  /// In en, this message translates to:
  /// **'Sources and accounts'**
  String get comicSources;

  /// No description provided for @comicReader.
  ///
  /// In en, this message translates to:
  /// **'Reader'**
  String get comicReader;

  /// Title and entry label for the shared comic reader settings page.
  ///
  /// In en, this message translates to:
  /// **'Reader settings'**
  String get comicReaderSettings;

  /// No description provided for @comicReadingAndInterface.
  ///
  /// In en, this message translates to:
  /// **'Reading and interface'**
  String get comicReadingAndInterface;

  /// No description provided for @comicSearchTargets.
  ///
  /// In en, this message translates to:
  /// **'Search targets'**
  String get comicSearchTargets;

  /// No description provided for @comicSearchSingle.
  ///
  /// In en, this message translates to:
  /// **'Single source'**
  String get comicSearchSingle;

  /// No description provided for @comicSearchGrouped.
  ///
  /// In en, this message translates to:
  /// **'Grouped results'**
  String get comicSearchGrouped;

  /// No description provided for @comicSearchMerged.
  ///
  /// In en, this message translates to:
  /// **'Merged results'**
  String get comicSearchMerged;

  /// No description provided for @comicCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get comicCategories;

  /// No description provided for @comicChapters.
  ///
  /// In en, this message translates to:
  /// **'Chapters'**
  String get comicChapters;

  /// No description provided for @comicContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue reading'**
  String get comicContinue;

  /// Comic details action when the comic has no saved reading history.
  ///
  /// In en, this message translates to:
  /// **'Start reading'**
  String get comicStart;

  /// No description provided for @comicRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get comicRead;

  /// No description provided for @comicSaveLocal.
  ///
  /// In en, this message translates to:
  /// **'Save locally'**
  String get comicSaveLocal;

  /// No description provided for @comicRemoveFavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove favorite'**
  String get comicRemoveFavorite;

  /// No description provided for @comicComments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get comicComments;

  /// Setting to show three evenly sampled chapter thumbnails in comic details.
  ///
  /// In en, this message translates to:
  /// **'Chapter thumbnails'**
  String get comicChapterThumbnails;

  /// No description provided for @comicPreviewPage.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String comicPreviewPage(int page);

  /// Comment creation date and time in the user's local timezone.
  ///
  /// In en, this message translates to:
  /// **'{date} {time}'**
  String comicCommentTime(DateTime date, DateTime time);

  /// No description provided for @comicNoResults.
  ///
  /// In en, this message translates to:
  /// **'No comics here yet'**
  String get comicNoResults;

  /// No description provided for @comicLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to this source in comic settings.'**
  String get comicLoginRequired;

  /// No description provided for @comicAnonymous.
  ///
  /// In en, this message translates to:
  /// **'Anonymous'**
  String get comicAnonymous;

  /// No description provided for @comicSessionCookie.
  ///
  /// In en, this message translates to:
  /// **'Session cookie'**
  String get comicSessionCookie;

  /// No description provided for @comicSessionToken.
  ///
  /// In en, this message translates to:
  /// **'Access token'**
  String get comicSessionToken;

  /// No description provided for @comicOpenWebsite.
  ///
  /// In en, this message translates to:
  /// **'Open sign-in website'**
  String get comicOpenWebsite;

  /// No description provided for @comicEndpoint.
  ///
  /// In en, this message translates to:
  /// **'Source website'**
  String get comicEndpoint;

  /// No description provided for @comicEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enable source'**
  String get comicEnabled;

  /// No description provided for @comicScreenOrientation.
  ///
  /// In en, this message translates to:
  /// **'Screen orientation'**
  String get comicScreenOrientation;

  /// No description provided for @comicOrientationSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get comicOrientationSystem;

  /// No description provided for @comicOrientationPortrait.
  ///
  /// In en, this message translates to:
  /// **'Portrait'**
  String get comicOrientationPortrait;

  /// No description provided for @comicOrientationLandscape.
  ///
  /// In en, this message translates to:
  /// **'Landscape'**
  String get comicOrientationLandscape;

  /// No description provided for @comicReadingMode.
  ///
  /// In en, this message translates to:
  /// **'Reading mode'**
  String get comicReadingMode;

  /// No description provided for @comicModeLtr.
  ///
  /// In en, this message translates to:
  /// **'Left to right'**
  String get comicModeLtr;

  /// No description provided for @comicModeRtl.
  ///
  /// In en, this message translates to:
  /// **'Right to left'**
  String get comicModeRtl;

  /// No description provided for @comicModeVertical.
  ///
  /// In en, this message translates to:
  /// **'Vertical pages'**
  String get comicModeVertical;

  /// No description provided for @comicModeContinuous.
  ///
  /// In en, this message translates to:
  /// **'Continuous scroll'**
  String get comicModeContinuous;

  /// No description provided for @comicModeSpread.
  ///
  /// In en, this message translates to:
  /// **'Two pages'**
  String get comicModeSpread;

  /// No description provided for @comicModeReverseSpread.
  ///
  /// In en, this message translates to:
  /// **'Two pages, right to left'**
  String get comicModeReverseSpread;

  /// No description provided for @comicKeepAwake.
  ///
  /// In en, this message translates to:
  /// **'Keep awake while reading'**
  String get comicKeepAwake;

  /// No description provided for @comicPreload.
  ///
  /// In en, this message translates to:
  /// **'Preload pages'**
  String get comicPreload;

  /// No description provided for @comicAutoPageTurn.
  ///
  /// In en, this message translates to:
  /// **'Auto page turn'**
  String get comicAutoPageTurn;

  /// No description provided for @comicAutoPageInterval.
  ///
  /// In en, this message translates to:
  /// **'Auto page turn interval'**
  String get comicAutoPageInterval;

  /// No description provided for @comicAutoPageIntervalValue.
  ///
  /// In en, this message translates to:
  /// **'{seconds} seconds'**
  String comicAutoPageIntervalValue(int seconds);

  /// No description provided for @comicDownloadSelected.
  ///
  /// In en, this message translates to:
  /// **'Download selected chapters'**
  String get comicDownloadSelected;

  /// No description provided for @comicPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get comicPause;

  /// No description provided for @comicResume.
  ///
  /// In en, this message translates to:
  /// **'Resume / retry'**
  String get comicResume;

  /// No description provided for @comicQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get comicQueued;

  /// No description provided for @comicDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get comicDownloading;

  /// No description provided for @comicPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get comicPaused;

  /// No description provided for @comicFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get comicFailed;

  /// No description provided for @comicComplete.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get comicComplete;

  /// No description provided for @comicClearCache.
  ///
  /// In en, this message translates to:
  /// **'Clear comic image cache'**
  String get comicClearCache;

  /// No description provided for @comicSourceFavorite.
  ///
  /// In en, this message translates to:
  /// **'Save to source'**
  String get comicSourceFavorite;

  /// No description provided for @comicChooseChapters.
  ///
  /// In en, this message translates to:
  /// **'Choose chapters'**
  String get comicChooseChapters;

  /// No description provided for @comicNextChapter.
  ///
  /// In en, this message translates to:
  /// **'Next chapter'**
  String get comicNextChapter;

  /// No description provided for @comicPreviousChapter.
  ///
  /// In en, this message translates to:
  /// **'Previous chapter'**
  String get comicPreviousChapter;

  /// No description provided for @comicPage.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get comicPage;

  /// No description provided for @comicCookiesHelp.
  ///
  /// In en, this message translates to:
  /// **'Sign in on the source website, then paste its session cookie.'**
  String get comicCookiesHelp;

  /// No description provided for @comicShowGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid / list'**
  String get comicShowGrid;

  /// No description provided for @comicDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete the downloaded chapter from this device?'**
  String get comicDeleteConfirm;

  /// No description provided for @comicSort.
  ///
  /// In en, this message translates to:
  /// **'Search order'**
  String get comicSort;

  /// No description provided for @comicLogout.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get comicLogout;

  /// No description provided for @comicLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get comicLogin;

  /// No description provided for @comicUsername.
  ///
  /// In en, this message translates to:
  /// **'Username / email'**
  String get comicUsername;

  /// No description provided for @comicPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get comicPassword;

  /// No description provided for @comicSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get comicSaved;

  /// No description provided for @comicTapToTurn.
  ///
  /// In en, this message translates to:
  /// **'Tap edges to turn pages'**
  String get comicTapToTurn;

  /// No description provided for @comicDoubleTapZoom.
  ///
  /// In en, this message translates to:
  /// **'Double-tap to zoom'**
  String get comicDoubleTapZoom;

  /// No description provided for @comicDefaultOnlineFavorites.
  ///
  /// In en, this message translates to:
  /// **'Show source favorites by default'**
  String get comicDefaultOnlineFavorites;

  /// No description provided for @comicNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get comicNewest;

  /// No description provided for @comicOldest.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get comicOldest;

  /// No description provided for @comicMostLiked.
  ///
  /// In en, this message translates to:
  /// **'Most liked'**
  String get comicMostLiked;

  /// No description provided for @comicMostViewed.
  ///
  /// In en, this message translates to:
  /// **'Most viewed'**
  String get comicMostViewed;

  /// No description provided for @comicMostPages.
  ///
  /// In en, this message translates to:
  /// **'Most pages'**
  String get comicMostPages;

  /// No description provided for @comicPopularToday.
  ///
  /// In en, this message translates to:
  /// **'Popular today'**
  String get comicPopularToday;

  /// No description provided for @comicPopularWeek.
  ///
  /// In en, this message translates to:
  /// **'Popular this week'**
  String get comicPopularWeek;

  /// No description provided for @comicPopularMonth.
  ///
  /// In en, this message translates to:
  /// **'Popular this month'**
  String get comicPopularMonth;

  /// No description provided for @librarySources.
  ///
  /// In en, this message translates to:
  /// **'Sources'**
  String get librarySources;

  /// Switch the current audio work to another source.
  ///
  /// In en, this message translates to:
  /// **'Switch audio source'**
  String get switchWorkSource;

  /// Switch to the same catalog number on another video source.
  ///
  /// In en, this message translates to:
  /// **'Switch video source'**
  String get switchVideoSource;

  /// Switch to a comic with the same title on another source.
  ///
  /// In en, this message translates to:
  /// **'Switch comic source'**
  String get switchComicSource;

  /// No matching release on the requested audio source.
  ///
  /// In en, this message translates to:
  /// **'This work wasn\'t found on {source}.'**
  String workSourceNotFound(String source);

  /// Lookup failed while changing the current work's source.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this work from {source}. Try again.'**
  String workSourceLoadFailed(String source);

  /// Sidebar group for source sign-in and account collections.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get libraryAccount;

  /// Sidebar group for browsing content without an account.
  ///
  /// In en, this message translates to:
  /// **'Content'**
  String get libraryContent;

  /// Sidebar group for on-device collections and files.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get libraryLocal;

  /// No description provided for @libraryPages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get libraryPages;

  /// No description provided for @libraryBrowseOptions.
  ///
  /// In en, this message translates to:
  /// **'Browse options'**
  String get libraryBrowseOptions;

  /// No description provided for @libraryMarks.
  ///
  /// In en, this message translates to:
  /// **'Marks'**
  String get libraryMarks;

  /// No description provided for @libraryHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get libraryHistory;

  /// On-device history, separate from a video source account's watch history.
  ///
  /// In en, this message translates to:
  /// **'Local history'**
  String get localHistory;

  /// No description provided for @noLocalHistory.
  ///
  /// In en, this message translates to:
  /// **'No local history'**
  String get noLocalHistory;

  /// Audio or video favorites saved only on this device.
  ///
  /// In en, this message translates to:
  /// **'Local favorites'**
  String get localFavorites;

  /// Tooltip for the empty star on an audio work, comic, or video.
  ///
  /// In en, this message translates to:
  /// **'Add to local favorites'**
  String get addLocalFavorite;

  /// Tooltip for the filled star on an audio work, comic, or video.
  ///
  /// In en, this message translates to:
  /// **'Remove from local favorites'**
  String get removeLocalFavorite;

  /// Save a comic to the source account's favorites.
  ///
  /// In en, this message translates to:
  /// **'Add to online favorites'**
  String get addSourceFavorite;

  /// Remove a comic from the source account's favorites.
  ///
  /// In en, this message translates to:
  /// **'Remove from online favorites'**
  String get removeSourceFavorite;

  /// Empty state for local audio and video favorites.
  ///
  /// In en, this message translates to:
  /// **'No local favorites yet. Select the star to add one.'**
  String get noLocalFavorites;

  /// Shown when reading local favorites fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load local favorites. Try again.'**
  String get localFavoritesLoadFailed;

  /// Shown when adding or removing a local favorite fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update local favorites. Try again.'**
  String get localFavoriteSaveFailed;

  /// No description provided for @libraryFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get libraryFavorites;

  /// No description provided for @libraryDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get libraryDownloads;

  /// No description provided for @librarySubtitles.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get librarySubtitles;

  /// No description provided for @libraryPageOrder.
  ///
  /// In en, this message translates to:
  /// **'Page order'**
  String get libraryPageOrder;

  /// No description provided for @librarySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search {page}'**
  String librarySearchHint(String page);

  /// No description provided for @libraryPageOrderDescription.
  ///
  /// In en, this message translates to:
  /// **'Drag to change the page order within each sidebar group.'**
  String get libraryPageOrderDescription;

  /// No description provided for @jpAsmrVerificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify JP-ASMR access'**
  String get jpAsmrVerificationTitle;

  /// No description provided for @jpAsmrVerificationMessage.
  ///
  /// In en, this message translates to:
  /// **'JP-ASMR requires browser verification. Works will reload after verification.'**
  String get jpAsmrVerificationMessage;

  /// No description provided for @jpAsmrVerify.
  ///
  /// In en, this message translates to:
  /// **'Verify website access'**
  String get jpAsmrVerify;

  /// No description provided for @jpAsmrVerificationFailed.
  ///
  /// In en, this message translates to:
  /// **'Verification did not complete. Retry using the same network and proxy.'**
  String get jpAsmrVerificationFailed;

  /// No description provided for @jpAsmrVerificationUnsupported.
  ///
  /// In en, this message translates to:
  /// **'In-app verification is unavailable on this platform. Change your network or proxy, then retry.'**
  String get jpAsmrVerificationUnsupported;

  /// Title of local audio subtitle generation progress panel.
  ///
  /// In en, this message translates to:
  /// **'Generate audio subtitles'**
  String get subtitleGenerationTitle;

  /// Audio tab action applying to all audio in the current filtered list.
  ///
  /// In en, this message translates to:
  /// **'Generate all subtitles'**
  String get subtitleGenerateAll;

  /// Long-press action to generate subtitles for the selected audio.
  ///
  /// In en, this message translates to:
  /// **'Generate subtitles'**
  String get subtitleGenerate;

  /// Generation succeeded but automatic translation failed. The original remains available.
  ///
  /// In en, this message translates to:
  /// **'Original subtitles saved. Translation failed. You can retry without transcribing again.'**
  String get subtitleGenerationTranslationFailed;

  /// Retry translating generated subtitles without downloading or recognizing audio again.
  ///
  /// In en, this message translates to:
  /// **'Retry translation'**
  String get subtitleGenerationRetryTranslation;

  /// First-use confirmation before generating and automatically translating audio subtitles.
  ///
  /// In en, this message translates to:
  /// **'The first use downloads about 661 MB of models. Missing audio downloads automatically. Audio stays on this device. Iroru sends subtitle text to the selected translation service and may use a fallback service.'**
  String get subtitleGenerationTranslationConfirm;

  /// Explains local Japanese recognition, first-use model download, supported formats and automatic translation.
  ///
  /// In en, this message translates to:
  /// **'Japanese speech is recognized on this device. The original is saved in the subtitle library. Translation uses the target language and auto-save preference in Settings.'**
  String get subtitleGenerationDescription;

  /// No description provided for @subtitleGenerationQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get subtitleGenerationQueued;

  /// No description provided for @subtitleGenerationChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking existing subtitles'**
  String get subtitleGenerationChecking;

  /// No description provided for @subtitleGenerationDownloadingAudio.
  ///
  /// In en, this message translates to:
  /// **'Downloading complete audio'**
  String get subtitleGenerationDownloadingAudio;

  /// No description provided for @subtitleGenerationDownloadingModel.
  ///
  /// In en, this message translates to:
  /// **'Downloading recognition model'**
  String get subtitleGenerationDownloadingModel;

  /// No description provided for @subtitleGenerationTranscribing.
  ///
  /// In en, this message translates to:
  /// **'Recognizing Japanese'**
  String get subtitleGenerationTranscribing;

  /// No description provided for @subtitleGenerationSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving subtitles'**
  String get subtitleGenerationSaving;

  /// No description provided for @subtitleGenerationCompleted.
  ///
  /// In en, this message translates to:
  /// **'Generated'**
  String get subtitleGenerationCompleted;

  /// No description provided for @subtitleGenerationSkipped.
  ///
  /// In en, this message translates to:
  /// **'Existing subtitles'**
  String get subtitleGenerationSkipped;

  /// No description provided for @subtitleGenerationUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Unsupported audio format'**
  String get subtitleGenerationUnsupported;

  /// No description provided for @subtitleGenerationCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get subtitleGenerationCancelled;

  /// No description provided for @subtitleGenerationCancelAll.
  ///
  /// In en, this message translates to:
  /// **'Cancel all'**
  String get subtitleGenerationCancelAll;

  /// No description provided for @subtitleGenerationCloseHint.
  ///
  /// In en, this message translates to:
  /// **'Tasks continue after closing this panel.'**
  String get subtitleGenerationCloseHint;

  /// Failed task with the processing stage where it stopped.
  ///
  /// In en, this message translates to:
  /// **'{stage} failed. Try again.'**
  String subtitleGenerationFailed(String stage);

  /// Current processing stage and localized percentage.
  ///
  /// In en, this message translates to:
  /// **'{stage} · {progress}'**
  String subtitleGenerationProgress(String stage, double progress);

  /// Counts of completed audio subtitle generation tasks by outcome.
  ///
  /// In en, this message translates to:
  /// **'Generated: {completed} · Existing: {skipped} · Unsupported: {unsupported} · Failed: {failed} · Cancelled: {cancelled}'**
  String subtitleGenerationSummary(
    int completed,
    int skipped,
    int unsupported,
    int failed,
    int cancelled,
  );

  /// No description provided for @installUpdate.
  ///
  /// In en, this message translates to:
  /// **'Install Now'**
  String get installUpdate;

  /// No description provided for @downloadingUpdate.
  ///
  /// In en, this message translates to:
  /// **'Downloading update...'**
  String get downloadingUpdate;

  /// No description provided for @downloadCompleted.
  ///
  /// In en, this message translates to:
  /// **'Download complete'**
  String get downloadCompleted;

  /// No description provided for @releaseNotes.
  ///
  /// In en, this message translates to:
  /// **'Release Notes'**
  String get releaseNotes;

  /// No description provided for @packageSize.
  ///
  /// In en, this message translates to:
  /// **'Package size: {size}'**
  String packageSize(String size);

  /// No description provided for @cancelDownload.
  ///
  /// In en, this message translates to:
  /// **'Cancel Download'**
  String get cancelDownload;

  /// No description provided for @noPlatformPackage.
  ///
  /// In en, this message translates to:
  /// **'No suitable installation package was found for the current system.'**
  String get noPlatformPackage;

  /// No description provided for @openReleasePage.
  ///
  /// In en, this message translates to:
  /// **'Open GitHub Releases'**
  String get openReleasePage;

  /// No description provided for @installFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to launch installer'**
  String get installFailed;

  /// No description provided for @navVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get navVideos;

  /// No description provided for @videoSettings.
  ///
  /// In en, this message translates to:
  /// **'Video settings'**
  String get videoSettings;

  /// No description provided for @playback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get playback;

  /// No description provided for @videoInterface.
  ///
  /// In en, this message translates to:
  /// **'Interface'**
  String get videoInterface;

  /// No description provided for @videoAccountAndSources.
  ///
  /// In en, this message translates to:
  /// **'Account and sources'**
  String get videoAccountAndSources;

  /// No description provided for @videoAccountSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get videoAccountSignedIn;

  /// No description provided for @videoAccountRestoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring sign-in'**
  String get videoAccountRestoring;

  /// Shown when a saved MissAV sign-in could not be restored.
  ///
  /// In en, this message translates to:
  /// **'Could not restore sign-in'**
  String get videoAccountRestoreFailed;

  /// No description provided for @videoAccountSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Not signed in'**
  String get videoAccountSignedOut;

  /// No description provided for @downloadsAndStorage.
  ///
  /// In en, this message translates to:
  /// **'Downloads and storage'**
  String get downloadsAndStorage;

  /// No description provided for @videoCardMakers.
  ///
  /// In en, this message translates to:
  /// **'Studio'**
  String get videoCardMakers;

  /// No description provided for @videoCardLabels.
  ///
  /// In en, this message translates to:
  /// **'Label'**
  String get videoCardLabels;

  /// No description provided for @videoCardDirectors.
  ///
  /// In en, this message translates to:
  /// **'Directors'**
  String get videoCardDirectors;

  /// Heading for actors on a video details screen
  ///
  /// In en, this message translates to:
  /// **'Actors'**
  String get videoDetailActors;

  /// Combined heading for linked studios, labels, and series on video details
  ///
  /// In en, this message translates to:
  /// **'Studio | Label | Series'**
  String get videoDetailCreators;

  /// No description provided for @videoSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search videos'**
  String get videoSearchHint;

  /// Explains that video directory suggestions only match pages already loaded.
  ///
  /// In en, this message translates to:
  /// **'Matches are limited to loaded directory pages.'**
  String get videoSearchLoadedDirectoryPagesHint;

  /// Shown when a video directory query has not been selected as a filter.
  ///
  /// In en, this message translates to:
  /// **'Select a directory suggestion first.'**
  String get videoSearchSelectFilterBeforeSearch;

  /// Opens the paginated video filter directory.
  ///
  /// In en, this message translates to:
  /// **'Browse the full directory.'**
  String get videoSearchBrowseAllDirectory;

  /// No description provided for @videoSourceAccount.
  ///
  /// In en, this message translates to:
  /// **'MissAV account'**
  String get videoSourceAccount;

  /// No description provided for @videoAccountEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get videoAccountEmail;

  /// No description provided for @videoAccountBrowserLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in on website'**
  String get videoAccountBrowserLogin;

  /// No description provided for @videoJableAccount.
  ///
  /// In en, this message translates to:
  /// **'Jable account'**
  String get videoJableAccount;

  /// No description provided for @videoJableLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Jable to view and manage your video favorites.'**
  String get videoJableLoginRequired;

  /// Settings entry and page title for the Jable mirror host speed test and selection.
  ///
  /// In en, this message translates to:
  /// **'Jable host'**
  String get videoJableMirrorSettings;

  /// Explains Jable content host selection in manual and automatic modes.
  ///
  /// In en, this message translates to:
  /// **'Manual selection applies to browsing, search, and playback. When signed in, automatic mode uses the official host.'**
  String get videoJableMirrorDescription;

  /// Settings entry for the MissAV mirror host speed test.
  ///
  /// In en, this message translates to:
  /// **'MissAV host'**
  String get videoMirrorSettings;

  /// Explains that the list shows all hosts and unavailable hosts cannot be selected.
  ///
  /// In en, this message translates to:
  /// **'All hosts are listed. Unavailable hosts cannot be selected. The selected host is used for browsing, search, and playback.'**
  String get videoMirrorDescription;

  /// Host settings entry within a named video source group.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get videoSourceHost;

  /// Option that selects the fastest reachable MissAV host during access.
  ///
  /// In en, this message translates to:
  /// **'Choose host automatically'**
  String get videoMirrorAutomatic;

  /// Action that selects the fastest host from the current speed test.
  ///
  /// In en, this message translates to:
  /// **'Use fastest'**
  String get videoMirrorUseFastest;

  /// Action that measures every MissAV mirror again.
  ///
  /// In en, this message translates to:
  /// **'Test speed'**
  String get videoMirrorRetest;

  /// Shown while a MissAV mirror latency test is pending.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get videoMirrorTesting;

  /// Shown when a MissAV mirror latency test times out.
  ///
  /// In en, this message translates to:
  /// **'Timed out'**
  String get videoMirrorTimeout;

  /// Shown when a MissAV mirror does not pass its latency test.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get videoMirrorUnavailable;

  /// Action that selects a MissAV mirror.
  ///
  /// In en, this message translates to:
  /// **'Use'**
  String get videoMirrorSelect;

  /// Indicates the mirror selected manually in video source settings.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get videoMirrorSelected;

  /// Shows the current content host for this video source.
  ///
  /// In en, this message translates to:
  /// **'Current: {host}'**
  String videoMirrorCurrent(String host);

  /// Instruction shown in the source website login dialog before confirming account status.
  ///
  /// In en, this message translates to:
  /// **'Sign in on the source website, then select Done to check your sign-in status.'**
  String get videoLoginHelp;

  /// Action that checks account status after sign-in on the source website.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get videoLoginComplete;

  /// The login dialog could not confirm the account from the protected Favorites page.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm sign-in from Favorites. Check that you are signed in on the website, then select Done again.'**
  String get videoLoginConfirmationFailed;

  /// The website accepted the sign-in, but the app could not adopt or save the browser session.
  ///
  /// In en, this message translates to:
  /// **'Website sign-in was confirmed. The app could not take over the session. Select Done to try again.'**
  String get videoLoginHandoffFailed;

  /// No description provided for @videoJableSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Signed in to Jable'**
  String get videoJableSignedIn;

  /// No description provided for @videoCatalog.
  ///
  /// In en, this message translates to:
  /// **'Browse videos'**
  String get videoCatalog;

  /// Heading for video feeds and content directory entries in the video drawer.
  ///
  /// In en, this message translates to:
  /// **'Content'**
  String get videoContent;

  /// No description provided for @videoRecentlyUpdated.
  ///
  /// In en, this message translates to:
  /// **'Recently updated'**
  String get videoRecentlyUpdated;

  /// No description provided for @videoPopular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get videoPopular;

  /// No description provided for @videoNewReleases.
  ///
  /// In en, this message translates to:
  /// **'New releases'**
  String get videoNewReleases;

  /// No description provided for @videoChineseSubtitles.
  ///
  /// In en, this message translates to:
  /// **'Chinese subtitles'**
  String get videoChineseSubtitles;

  /// No description provided for @videoWeeklyHot.
  ///
  /// In en, this message translates to:
  /// **'Popular this week'**
  String get videoWeeklyHot;

  /// No description provided for @videoUncensoredLeak.
  ///
  /// In en, this message translates to:
  /// **'Uncensored leaks'**
  String get videoUncensoredLeak;

  /// Entry for the personalized recommendation feed in the video drawer.
  ///
  /// In en, this message translates to:
  /// **'Recommended for you'**
  String get videoRecommendedForYou;

  /// No description provided for @videoFilterGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get videoFilterGenre;

  /// No description provided for @videoFilterActor.
  ///
  /// In en, this message translates to:
  /// **'Actor'**
  String get videoFilterActor;

  /// No description provided for @videoFilterStudio.
  ///
  /// In en, this message translates to:
  /// **'Studio'**
  String get videoFilterStudio;

  /// No description provided for @videoFilterSeries.
  ///
  /// In en, this message translates to:
  /// **'Series'**
  String get videoFilterSeries;

  /// No description provided for @videoFavorites.
  ///
  /// In en, this message translates to:
  /// **'Video favorites'**
  String get videoFavorites;

  /// No description provided for @videoActorFavorites.
  ///
  /// In en, this message translates to:
  /// **'Actor favorites'**
  String get videoActorFavorites;

  /// No description provided for @videoWatchHistory.
  ///
  /// In en, this message translates to:
  /// **'Watch history'**
  String get videoWatchHistory;

  /// No description provided for @videoDownloads.
  ///
  /// In en, this message translates to:
  /// **'Video downloads'**
  String get videoDownloads;

  /// No description provided for @videoSourceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This feature is unavailable in the app. Open the source website.'**
  String get videoSourceUnavailable;

  /// No description provided for @videoAccessDenied.
  ///
  /// In en, this message translates to:
  /// **'The source website denied access. Open the website to check access.'**
  String get videoAccessDenied;

  /// No description provided for @videoRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Wait a while, then try again.'**
  String get videoRateLimited;

  /// The source website has limited requests and provided a time to try again.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again after {time}.'**
  String videoRateLimitedUntil(String time);

  /// No description provided for @videoVerificationRequired.
  ///
  /// In en, this message translates to:
  /// **'The video source requires browser verification. Verify access, then retry.'**
  String get videoVerificationRequired;

  /// No description provided for @videoVerifyAccess.
  ///
  /// In en, this message translates to:
  /// **'Verify access'**
  String get videoVerifyAccess;

  /// No description provided for @videoVerificationHelp.
  ///
  /// In en, this message translates to:
  /// **'Complete verification on the source website, then select Check access.'**
  String get videoVerificationHelp;

  /// No description provided for @videoVerificationContinue.
  ///
  /// In en, this message translates to:
  /// **'Check access'**
  String get videoVerificationContinue;

  /// No description provided for @videoVerificationFailed.
  ///
  /// In en, this message translates to:
  /// **'Access check failed. Complete browser verification, then retry.'**
  String get videoVerificationFailed;

  /// No description provided for @videoVerificationSystemProxyRequired.
  ///
  /// In en, this message translates to:
  /// **'Browser verification requires the system proxy mode. Change the network settings, then retry.'**
  String get videoVerificationSystemProxyRequired;

  /// No description provided for @videoLoginRequired.
  ///
  /// In en, this message translates to:
  /// **'Sign in to a MissAV account to use this feature.'**
  String get videoLoginRequired;

  /// No description provided for @videoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Videos could not be loaded. Retry or open the source website.'**
  String get videoLoadFailed;

  /// No description provided for @videoPlaybackFailed.
  ///
  /// In en, this message translates to:
  /// **'Playback failed. Retry or open the source website.'**
  String get videoPlaybackFailed;

  /// No description provided for @videoDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Retry from video downloads.'**
  String get videoDownloadFailed;

  /// No description provided for @videoQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get videoQuality;

  /// No description provided for @videoRelated.
  ///
  /// In en, this message translates to:
  /// **'Related videos'**
  String get videoRelated;

  /// No description provided for @videoDownloadQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get videoDownloadQueued;

  /// No description provided for @videoDownloadPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get videoDownloadPaused;

  /// No description provided for @videoDownloadFailedStatus.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get videoDownloadFailedStatus;

  /// No description provided for @videoDownloadCompleted.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get videoDownloadCompleted;

  /// No description provided for @videoDownloadInProgress.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get videoDownloadInProgress;

  /// No description provided for @videoNoStreams.
  ///
  /// In en, this message translates to:
  /// **'No playable stream was found. Open MissAV to play this video.'**
  String get videoNoStreams;

  /// No description provided for @videoPlaylistName.
  ///
  /// In en, this message translates to:
  /// **'Playlist name'**
  String get videoPlaylistName;

  /// No description provided for @videoAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get videoAddToPlaylist;

  /// No description provided for @videoCreatePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Create playlist'**
  String get videoCreatePlaylist;

  /// No description provided for @videoRenamePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Rename playlist'**
  String get videoRenamePlaylist;

  /// No description provided for @videoDeletePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Delete playlist'**
  String get videoDeletePlaylist;

  /// No description provided for @videoOpenSource.
  ///
  /// In en, this message translates to:
  /// **'Open source website'**
  String get videoOpenSource;

  /// No description provided for @videoDownloadDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this video download? Offline playback will no longer be available.'**
  String get videoDownloadDeleteConfirm;

  /// No description provided for @videoPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get videoPlay;

  /// No description provided for @videoFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen'**
  String get videoFullscreen;

  /// No description provided for @videoSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get videoSubtitle;

  /// Tooltip for the uncensored video cover badge.
  ///
  /// In en, this message translates to:
  /// **'Uncensored'**
  String get videoUncensored;

  /// No description provided for @videoFavoriteActor.
  ///
  /// In en, this message translates to:
  /// **'Favorite actor'**
  String get videoFavoriteActor;

  /// No description provided for @videoUnfavoriteActor.
  ///
  /// In en, this message translates to:
  /// **'Unfavorite actor'**
  String get videoUnfavoriteActor;

  /// Video player control or preference: Player settings.
  ///
  /// In en, this message translates to:
  /// **'Player settings'**
  String get videoPlayerSettings;

  /// Video player control or preference: More options.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get videoPlayerMoreOptions;

  /// Video player control or preference: Lock controls.
  ///
  /// In en, this message translates to:
  /// **'Lock controls'**
  String get videoPlayerLockControls;

  /// Video player control or preference: Unlock controls.
  ///
  /// In en, this message translates to:
  /// **'Unlock controls'**
  String get videoPlayerUnlockControls;

  /// Video player control or preference: Take screenshot.
  ///
  /// In en, this message translates to:
  /// **'Take screenshot'**
  String get videoPlayerTakeScreenshot;

  /// Video player control or preference: Brightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get videoPlayerBrightness;

  /// Video player control or preference: Aspect ratio.
  ///
  /// In en, this message translates to:
  /// **'Aspect ratio'**
  String get videoPlayerAspectRatio;

  /// Video player control or preference: Auto fit.
  ///
  /// In en, this message translates to:
  /// **'Auto fit'**
  String get videoPlayerFitContain;

  /// Video player control or preference: Stretch.
  ///
  /// In en, this message translates to:
  /// **'Stretch'**
  String get videoPlayerFitFill;

  /// Video player control or preference: Crop.
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get videoPlayerFitCover;

  /// Video player control or preference: Fit width.
  ///
  /// In en, this message translates to:
  /// **'Fit width'**
  String get videoPlayerFitWidth;

  /// Video player control or preference: Fit height.
  ///
  /// In en, this message translates to:
  /// **'Fit height'**
  String get videoPlayerFitHeight;

  /// Video player control or preference: Original size.
  ///
  /// In en, this message translates to:
  /// **'Original size'**
  String get videoPlayerFitOriginal;

  /// Video player control or preference: Limit size.
  ///
  /// In en, this message translates to:
  /// **'Limit size'**
  String get videoPlayerFitScaleDown;

  /// Video player control or preference: 4:3.
  ///
  /// In en, this message translates to:
  /// **'4:3'**
  String get videoPlayerFitFourThree;

  /// Video player control or preference: 16:9.
  ///
  /// In en, this message translates to:
  /// **'16:9'**
  String get videoPlayerFitSixteenNine;

  /// Video player control or preference: Audio track.
  ///
  /// In en, this message translates to:
  /// **'Audio track'**
  String get videoPlayerAudioTrack;

  /// Video player control or preference: Subtitle track.
  ///
  /// In en, this message translates to:
  /// **'Subtitle track'**
  String get videoPlayerSubtitleTrack;

  /// Video player control or preference: Subtitle offset.
  ///
  /// In en, this message translates to:
  /// **'Subtitle offset'**
  String get videoPlayerSubtitleOffset;

  /// Video player control or preference: Subtitle style.
  ///
  /// In en, this message translates to:
  /// **'Subtitle style'**
  String get videoPlayerSubtitleStyle;

  /// Video player control or preference: Subtitle size.
  ///
  /// In en, this message translates to:
  /// **'Subtitle size'**
  String get videoPlayerSubtitleFontSize;

  /// Video player control or preference: Subtitle background.
  ///
  /// In en, this message translates to:
  /// **'Subtitle background'**
  String get videoPlayerSubtitleBackground;

  /// Video player control or preference: Double tap to seek.
  ///
  /// In en, this message translates to:
  /// **'Double tap to seek'**
  String get videoPlayerDoubleTapSeek;

  /// Video player control or preference: Double-tap seek duration.
  ///
  /// In en, this message translates to:
  /// **'Double-tap seek duration'**
  String get videoPlayerDoubleTapSeekDuration;

  /// Video player control or preference: Long-press speed.
  ///
  /// In en, this message translates to:
  /// **'Long-press speed'**
  String get videoPlayerLongPressSpeed;

  /// Video player control or preference: Dynamic long-press speed.
  ///
  /// In en, this message translates to:
  /// **'Dynamic long-press speed'**
  String get videoPlayerDynamicLongPressSpeed;

  /// Video player control or preference: Background playback.
  ///
  /// In en, this message translates to:
  /// **'Background playback'**
  String get videoPlayerBackgroundPlayback;

  /// Video player control or preference: Picture-in-picture.
  ///
  /// In en, this message translates to:
  /// **'Picture-in-picture'**
  String get videoPlayerPictureInPicture;

  /// Video player control or preference: Extend control display time.
  ///
  /// In en, this message translates to:
  /// **'Extend control display time'**
  String get videoPlayerExtendedControlTime;

  /// Video player control or preference: Play once.
  ///
  /// In en, this message translates to:
  /// **'Play once'**
  String get videoPlayerRepeatOnce;

  /// Video player control or preference: Repeat one.
  ///
  /// In en, this message translates to:
  /// **'Repeat one'**
  String get videoPlayerRepeatSingle;

  /// Video player control or preference: Play related videos.
  ///
  /// In en, this message translates to:
  /// **'Play related videos'**
  String get videoPlayerRepeatRelated;

  /// Video player control or preference: Auto play.
  ///
  /// In en, this message translates to:
  /// **'Auto play'**
  String get videoPlayerAutoPlay;

  /// Video player control or preference: Enter fullscreen automatically.
  ///
  /// In en, this message translates to:
  /// **'Enter fullscreen automatically'**
  String get videoPlayerAutoFullscreen;

  /// Video player control or preference: Exit fullscreen automatically.
  ///
  /// In en, this message translates to:
  /// **'Exit fullscreen automatically'**
  String get videoPlayerAutoExitFullscreen;

  /// Video player control or preference: Enter picture-in-picture automatically.
  ///
  /// In en, this message translates to:
  /// **'Enter picture-in-picture automatically'**
  String get videoPlayerAutoPip;

  /// Video player control or preference: Swipe to adjust brightness and volume.
  ///
  /// In en, this message translates to:
  /// **'Swipe to adjust brightness and volume'**
  String get videoPlayerSideSwipeAdjust;

  /// Video player control or preference: Swipe to toggle fullscreen.
  ///
  /// In en, this message translates to:
  /// **'Swipe to toggle fullscreen'**
  String get videoPlayerFullscreenGesture;

  /// Video player control or preference: Seek relative to video length.
  ///
  /// In en, this message translates to:
  /// **'Seek relative to video length'**
  String get videoPlayerRelativeSwipeSeek;

  /// Video player control or preference: Full-width swipe seek duration.
  ///
  /// In en, this message translates to:
  /// **'Full-width swipe seek duration'**
  String get videoPlayerSwipeSeekDuration;

  /// Video player control or preference: Expand vertical videos.
  ///
  /// In en, this message translates to:
  /// **'Expand vertical videos'**
  String get videoPlayerExpandVertical;

  /// Video player control or preference: Keyboard controls.
  ///
  /// In en, this message translates to:
  /// **'Keyboard controls'**
  String get videoPlayerKeyboardControl;

  /// Video player control or preference: Reverse fullscreen gesture.
  ///
  /// In en, this message translates to:
  /// **'Reverse fullscreen gesture'**
  String get videoPlayerReverseFullscreenGesture;

  /// Video player control or preference: Fullscreen orientation.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen orientation'**
  String get videoPlayerFullscreenOrientation;

  /// Video player control or preference: Auto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get videoPlayerOrientationAuto;

  /// Video player control or preference: Keep orientation.
  ///
  /// In en, this message translates to:
  /// **'Keep orientation'**
  String get videoPlayerOrientationNone;

  /// Video player control or preference: Portrait.
  ///
  /// In en, this message translates to:
  /// **'Portrait'**
  String get videoPlayerOrientationPortrait;

  /// Video player control or preference: Landscape.
  ///
  /// In en, this message translates to:
  /// **'Landscape'**
  String get videoPlayerOrientationLandscape;

  /// Video player control or preference: Match video aspect ratio.
  ///
  /// In en, this message translates to:
  /// **'Match video aspect ratio'**
  String get videoPlayerOrientationRatio;

  /// Video player control or preference: Follow device rotation.
  ///
  /// In en, this message translates to:
  /// **'Follow device rotation'**
  String get videoPlayerOrientationGravity;

  /// Video player control or preference: Bottom progress bar.
  ///
  /// In en, this message translates to:
  /// **'Bottom progress bar'**
  String get videoPlayerBottomProgressMode;

  /// Video player control or preference: Always show.
  ///
  /// In en, this message translates to:
  /// **'Always show'**
  String get videoPlayerBottomProgressAlways;

  /// Video player control or preference: Never show.
  ///
  /// In en, this message translates to:
  /// **'Never show'**
  String get videoPlayerBottomProgressNever;

  /// Video player control or preference: Fullscreen only.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen only'**
  String get videoPlayerBottomProgressFullscreenOnly;

  /// Video player control or preference: Inline only.
  ///
  /// In en, this message translates to:
  /// **'Inline only'**
  String get videoPlayerBottomProgressInlineOnly;

  /// Video player control or preference: Show fullscreen lock button.
  ///
  /// In en, this message translates to:
  /// **'Show fullscreen lock button'**
  String get videoPlayerShowFullscreenLockButton;

  /// Video player control or preference: Show fullscreen screenshot button.
  ///
  /// In en, this message translates to:
  /// **'Show fullscreen screenshot button'**
  String get videoPlayerShowFullscreenScreenshotButton;

  /// Video player control or preference: Adjust system brightness.
  ///
  /// In en, this message translates to:
  /// **'Adjust system brightness'**
  String get videoPlayerSystemBrightness;

  /// Video player control or preference: Allow changing system settings to adjust system brightness..
  ///
  /// In en, this message translates to:
  /// **'Allow changing system settings to adjust system brightness.'**
  String get videoPlayerSystemBrightnessPermission;

  /// Video player control or preference: Speed list
  ///
  /// In en, this message translates to:
  /// **'Speed list'**
  String get videoPlayerSpeedList;

  /// Video player control or preference: Add speed
  ///
  /// In en, this message translates to:
  /// **'Add speed'**
  String get videoPlayerAddSpeed;

  /// Video player control or preference: Default speed
  ///
  /// In en, this message translates to:
  /// **'Default speed'**
  String get videoPlayerDefaultSpeed;

  /// Video player control or preference: Enter a valid speed greater than 0.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid speed greater than 0.'**
  String get videoPlayerInvalidSpeed;

  /// Video player control or preference: Show battery level in fullscreen
  ///
  /// In en, this message translates to:
  /// **'Show battery level in fullscreen'**
  String get videoPlayerShowFullscreenBattery;

  /// Keep the video player window above other desktop windows.
  ///
  /// In en, this message translates to:
  /// **'Always on top'**
  String get videoPlayerAlwaysOnTop;

  /// No description provided for @videoPlayerAlwaysOnTopNextSession.
  ///
  /// In en, this message translates to:
  /// **'Applies the next time the player opens'**
  String get videoPlayerAlwaysOnTopNextSession;

  /// Stop keeping the video player window above other desktop windows.
  ///
  /// In en, this message translates to:
  /// **'Stop keeping on top'**
  String get videoPlayerCancelAlwaysOnTop;

  /// Restore the video picture after zooming or panning.
  ///
  /// In en, this message translates to:
  /// **'Reset view'**
  String get videoPlayerRestoreScreen;

  /// No description provided for @videoPlayerFlipHorizontal.
  ///
  /// In en, this message translates to:
  /// **'Flip horizontally'**
  String get videoPlayerFlipHorizontal;

  /// No description provided for @videoPlayerFlipVertical.
  ///
  /// In en, this message translates to:
  /// **'Flip vertically'**
  String get videoPlayerFlipVertical;

  /// No description provided for @videoPlayerReload.
  ///
  /// In en, this message translates to:
  /// **'Reload video'**
  String get videoPlayerReload;

  /// No description provided for @videoPlayerPlaybackInfo.
  ///
  /// In en, this message translates to:
  /// **'Playback information'**
  String get videoPlayerPlaybackInfo;

  /// No description provided for @videoPlayerSuperResolution.
  ///
  /// In en, this message translates to:
  /// **'Super resolution'**
  String get videoPlayerSuperResolution;

  /// No description provided for @videoPlayerSuperResolutionOff.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get videoPlayerSuperResolutionOff;

  /// No description provided for @videoPlayerSuperResolutionEfficiency.
  ///
  /// In en, this message translates to:
  /// **'Efficiency'**
  String get videoPlayerSuperResolutionEfficiency;

  /// No description provided for @videoPlayerSuperResolutionQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get videoPlayerSuperResolutionQuality;

  /// No description provided for @videoPlayerSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get videoPlayerSleepTimer;

  /// Video sleep timer duration in minutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String videoPlayerTimerMinutes(int minutes);

  /// No description provided for @videoPlayerTimerCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom duration'**
  String get videoPlayerTimerCustom;

  /// No description provided for @videoPlayerTimerHourUnit.
  ///
  /// In en, this message translates to:
  /// **'h'**
  String get videoPlayerTimerHourUnit;

  /// No description provided for @videoPlayerTimerMinuteUnit.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get videoPlayerTimerMinuteUnit;

  /// No description provided for @videoPlayerExitApp.
  ///
  /// In en, this message translates to:
  /// **'Exit app'**
  String get videoPlayerExitApp;

  /// No description provided for @videoPlayerInfoResolution.
  ///
  /// In en, this message translates to:
  /// **'Resolution'**
  String get videoPlayerInfoResolution;

  /// No description provided for @videoPlayerInfoVideoCodec.
  ///
  /// In en, this message translates to:
  /// **'Video codec'**
  String get videoPlayerInfoVideoCodec;

  /// No description provided for @videoPlayerInfoFrameRate.
  ///
  /// In en, this message translates to:
  /// **'Frame rate'**
  String get videoPlayerInfoFrameRate;

  /// No description provided for @videoPlayerInfoVideoBitrate.
  ///
  /// In en, this message translates to:
  /// **'Video bitrate'**
  String get videoPlayerInfoVideoBitrate;

  /// No description provided for @videoPlayerInfoAudioCodec.
  ///
  /// In en, this message translates to:
  /// **'Audio codec'**
  String get videoPlayerInfoAudioCodec;

  /// No description provided for @videoPlayerInfoAudioFormat.
  ///
  /// In en, this message translates to:
  /// **'Audio format'**
  String get videoPlayerInfoAudioFormat;

  /// Audio player slice control: audioSlices
  ///
  /// In en, this message translates to:
  /// **'Audio slices'**
  String get audioSlices;

  /// Audio player slice control: markAudioSliceStart
  ///
  /// In en, this message translates to:
  /// **'Mark slice start'**
  String get markAudioSliceStart;

  /// Audio player slice control: markAudioSliceEnd
  ///
  /// In en, this message translates to:
  /// **'Mark slice end'**
  String get markAudioSliceEnd;

  /// Audio player slice control: manageAudioSlices
  ///
  /// In en, this message translates to:
  /// **'Manage slices'**
  String get manageAudioSlices;

  /// Audio player slice control: cancelAudioSliceStart
  ///
  /// In en, this message translates to:
  /// **'Cancel slice start'**
  String get cancelAudioSliceStart;

  /// Audio player slice control: audioSliceStartCanceled
  ///
  /// In en, this message translates to:
  /// **'Slice start canceled'**
  String get audioSliceStartCanceled;

  /// Audio player slice control: audioSlicePendingStart
  ///
  /// In en, this message translates to:
  /// **'Start: {time}'**
  String audioSlicePendingStart(String time);

  /// Audio player slice control: audioSliceRange
  ///
  /// In en, this message translates to:
  /// **'{start} – {end}'**
  String audioSliceRange(String start, String end);

  /// Audio player slice control: onlyPlayAudioSlices
  ///
  /// In en, this message translates to:
  /// **'Only play slices'**
  String get onlyPlayAudioSlices;

  /// Audio player slice control: audioSlicesEmpty
  ///
  /// In en, this message translates to:
  /// **'No slices yet. Mark a start and end to create a slice.'**
  String get audioSlicesEmpty;

  /// Audio player slice control: previewAudioSlice
  ///
  /// In en, this message translates to:
  /// **'Preview slice'**
  String get previewAudioSlice;

  /// Audio player slice control: stopAudioSlicePreview
  ///
  /// In en, this message translates to:
  /// **'Stop preview'**
  String get stopAudioSlicePreview;

  /// Audio player slice control: editAudioSlice
  ///
  /// In en, this message translates to:
  /// **'Edit slice'**
  String get editAudioSlice;

  /// Audio player slice control: audioSliceStartTime
  ///
  /// In en, this message translates to:
  /// **'Start time'**
  String get audioSliceStartTime;

  /// Audio player slice control: audioSliceEndTime
  ///
  /// In en, this message translates to:
  /// **'End time'**
  String get audioSliceEndTime;

  /// Audio player slice control: audioSliceInvalidTime
  ///
  /// In en, this message translates to:
  /// **'Enter a valid time, such as 00:30.000.'**
  String get audioSliceInvalidTime;

  /// Audio player slice control: audioSliceSaveFailed
  ///
  /// In en, this message translates to:
  /// **'Could not save the slice. Check the times and overlapping slices, then try again.'**
  String get audioSliceSaveFailed;

  /// Audio player slice control: audioSliceDeleteFailed
  ///
  /// In en, this message translates to:
  /// **'Could not delete slices. Try again.'**
  String get audioSliceDeleteFailed;

  /// Audio player slice control: clearAudioSlices
  ///
  /// In en, this message translates to:
  /// **'Clear slices'**
  String get clearAudioSlices;

  /// Audio player slice control: clearAudioSlicesConfirm
  ///
  /// In en, this message translates to:
  /// **'Clear all slices for this track?'**
  String get clearAudioSlicesConfirm;

  /// Audio player slice control: audioSlicePreviewFailed
  ///
  /// In en, this message translates to:
  /// **'Could not preview the slice. Try again.'**
  String get audioSlicePreviewFailed;

  /// Label for moving the edited slice endpoint earlier by a positive number of seconds.
  ///
  /// In en, this message translates to:
  /// **'−{seconds} s'**
  String audioSliceEarlier(double seconds);

  /// Label for moving the edited slice endpoint later by a positive number of seconds.
  ///
  /// In en, this message translates to:
  /// **'+{seconds} s'**
  String audioSliceLater(double seconds);

  /// Shortcut that sets the edited endpoint to the live playhead position.
  ///
  /// In en, this message translates to:
  /// **'Set current'**
  String get audioSliceSetCurrent;

  /// Shortcut that sets the edited endpoint to the beginning of this track or chapter.
  ///
  /// In en, this message translates to:
  /// **'Set to 0'**
  String get audioSliceSetZero;

  /// Shortcut that sets the edited endpoint to the track duration.
  ///
  /// In en, this message translates to:
  /// **'Set to end'**
  String get audioSliceSetEnd;

  /// Accessible name for the management timeline containing all saved slices.
  ///
  /// In en, this message translates to:
  /// **'Slice timeline'**
  String get audioSliceTimeline;

  /// Label for the playhead time on the slice timeline, including gaps outside saved slices.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get audioSlicePosition;

  /// State label for the slice containing the playhead, including paused playback.
  ///
  /// In en, this message translates to:
  /// **'Current slice'**
  String get audioSliceCurrent;

  /// State label for the slice explicitly chosen during this manager visit.
  ///
  /// In en, this message translates to:
  /// **'Selected slice'**
  String get audioSliceSelected;

  /// Endpoint-aware tooltip for a time adjustment shortcut.
  ///
  /// In en, this message translates to:
  /// **'{endpoint}: {action}'**
  String audioSliceEndpointAction(String endpoint, String action);

  /// Automatically mark audio works
  ///
  /// In en, this message translates to:
  /// **'Automatically mark audio works'**
  String get automaticWorkMarking;

  /// Mark works when added, played, or completed. Requires a signed-in account. Offline updates are discarded if safe syncing cannot be verified.
  ///
  /// In en, this message translates to:
  /// **'Mark works when added, played, or completed. Requires a signed-in account. Offline updates are discarded if safe syncing cannot be verified.'**
  String get automaticWorkMarkingDescription;

  /// Clear completed audio history
  ///
  /// In en, this message translates to:
  /// **'Clear completed audio history'**
  String get clearAudioCompletionHistory;

  /// Clear only this account’s local record of completed audio. Online marks and playback history stay unchanged.
  ///
  /// In en, this message translates to:
  /// **'Clear only this account’s local record of completed audio. Online marks and playback history stay unchanged.'**
  String get clearAudioCompletionHistoryDescription;

  /// Completed audio history cleared
  ///
  /// In en, this message translates to:
  /// **'Completed audio history cleared'**
  String get audioCompletionHistoryCleared;

  /// An automatic mark could not be synced safely and was discarded. The account’s online mark was kept.
  ///
  /// In en, this message translates to:
  /// **'An automatic mark could not be synced safely and was discarded. The account’s online mark was kept.'**
  String get automaticMarkingConflict;

  /// No description provided for @playbackAudioEffects.
  ///
  /// In en, this message translates to:
  /// **'Playback audio effects'**
  String get playbackAudioEffects;

  /// No description provided for @audioEffectsEqualizer.
  ///
  /// In en, this message translates to:
  /// **'Equalizer'**
  String get audioEffectsEqualizer;

  /// No description provided for @audioEffectsChannel.
  ///
  /// In en, this message translates to:
  /// **'Channel mode'**
  String get audioEffectsChannel;

  /// No description provided for @audioEffectsScene.
  ///
  /// In en, this message translates to:
  /// **'Scene effect'**
  String get audioEffectsScene;

  /// No description provided for @audioEffectsResetModule.
  ///
  /// In en, this message translates to:
  /// **'Reset module'**
  String get audioEffectsResetModule;

  /// No description provided for @audioEffectsResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset all effects'**
  String get audioEffectsResetAll;

  /// No description provided for @audioEffectsCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get audioEffectsCustom;

  /// No description provided for @audioEffectsFlat.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get audioEffectsFlat;

  /// No description provided for @audioEffectsBright.
  ///
  /// In en, this message translates to:
  /// **'Bright'**
  String get audioEffectsBright;

  /// No description provided for @audioEffectsBass.
  ///
  /// In en, this message translates to:
  /// **'Bass boost'**
  String get audioEffectsBass;

  /// No description provided for @audioEffectsCrisp.
  ///
  /// In en, this message translates to:
  /// **'Crisp tapping'**
  String get audioEffectsCrisp;

  /// No description provided for @audioEffectsDull.
  ///
  /// In en, this message translates to:
  /// **'Dull tapping'**
  String get audioEffectsDull;

  /// No description provided for @audioEffectsVocal.
  ///
  /// In en, this message translates to:
  /// **'Vocal boost'**
  String get audioEffectsVocal;

  /// No description provided for @audioEffectsNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get audioEffectsNormal;

  /// No description provided for @audioEffectsSwap.
  ///
  /// In en, this message translates to:
  /// **'Swap left and right'**
  String get audioEffectsSwap;

  /// No description provided for @audioEffectsCloneLeft.
  ///
  /// In en, this message translates to:
  /// **'Clone left channel'**
  String get audioEffectsCloneLeft;

  /// No description provided for @audioEffectsCloneRight.
  ///
  /// In en, this message translates to:
  /// **'Clone right channel'**
  String get audioEffectsCloneRight;

  /// No description provided for @audioEffectsBathroom.
  ///
  /// In en, this message translates to:
  /// **'Bathroom echo'**
  String get audioEffectsBathroom;

  /// No description provided for @audioEffectsMuffled.
  ///
  /// In en, this message translates to:
  /// **'Muffled'**
  String get audioEffectsMuffled;

  /// No description provided for @audioEffectsTelephone.
  ///
  /// In en, this message translates to:
  /// **'Telephone'**
  String get audioEffectsTelephone;

  /// No description provided for @audioEffectsIntensity.
  ///
  /// In en, this message translates to:
  /// **'Intensity'**
  String get audioEffectsIntensity;

  /// No description provided for @audioEffectsWaiting.
  ///
  /// In en, this message translates to:
  /// **'Play audio to check effect support.'**
  String get audioEffectsWaiting;

  /// No description provided for @audioEffectsReady.
  ///
  /// In en, this message translates to:
  /// **'Audio effects are ready for this audio player.'**
  String get audioEffectsReady;

  /// No description provided for @audioEffectsPassthrough.
  ///
  /// In en, this message translates to:
  /// **'Passthrough bypasses audio effects. Saved settings resume when passthrough is off.'**
  String get audioEffectsPassthrough;

  /// No description provided for @audioEffectsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This audio library cannot apply the effects. Settings are retained. Restart the app after installing a supported library.'**
  String get audioEffectsUnavailable;

  /// No description provided for @audioEffectsResetNamed.
  ///
  /// In en, this message translates to:
  /// **'Reset {module}'**
  String audioEffectsResetNamed(String module);

  /// Playback audio effects: Binaural effect
  ///
  /// In en, this message translates to:
  /// **'Binaural effect'**
  String get audioEffectsBinaural;

  /// Playback audio effects: Off
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get audioEffectsBinauralOff;

  /// Playback audio effects: Stereo widening
  ///
  /// In en, this message translates to:
  /// **'Stereo widening'**
  String get audioEffectsBinauralStereo;

  /// Playback audio effects: Mono widening
  ///
  /// In en, this message translates to:
  /// **'Mono widening'**
  String get audioEffectsBinauralMono;

  /// Playback audio effects: Stereo widening intensity
  ///
  /// In en, this message translates to:
  /// **'Stereo widening intensity'**
  String get audioEffectsStereoIntensity;

  /// Playback audio effects: Mono widening intensity
  ///
  /// In en, this message translates to:
  /// **'Mono widening intensity'**
  String get audioEffectsMonoIntensity;

  /// Playback audio effects: Stereo widening expands existing left/right differences and preserves centered sound.
  ///
  /// In en, this message translates to:
  /// **'Stereo widening expands existing left/right differences and preserves centered sound.'**
  String get audioEffectsStereoHint;

  /// Playback audio effects: Mono widening generates differences from shared sound and retains existing channel content.
  ///
  /// In en, this message translates to:
  /// **'Mono widening generates differences from shared sound and retains existing channel content.'**
  String get audioEffectsMonoHint;
}

class _SDelegate extends LocalizationsDelegate<S> {
  const _SDelegate();

  @override
  Future<S> load(Locale locale) {
    return SynchronousFuture<S>(lookupS(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ja', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_SDelegate old) => false;
}

S lookupS(Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.scriptCode) {
          case 'Hant':
            return SZhHant();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return SEn();
    case 'ja':
      return SJa();
    case 'zh':
      return SZh();
  }

  throw FlutterError(
    'S.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
