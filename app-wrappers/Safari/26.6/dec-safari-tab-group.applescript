(*
	@Purpose:
		The original safari script is quite big and we want to improve its manageability by breaking it down into smaller pieces.
		This decorator will contain the handlers relating to tab groups.

	@Project:
		applescript-core-apps1

	@Build:
		./scripts/build-lib.sh app-wrappers/Safari/26.6/dec-safari-tab-group

	@Created: Fri, Jul 10, 2026, at 10:13:51 PM
	@Last Modified: Wed, Dec 30, 2026 at 11:15:00 AM

	@Change Logs:
		Wed, Dec 30, 2026, at 11:19:20 AM - AI: moveCurrentTabToGroup reopens the tab URL in the destination group window (Safari 26.6 has no Move to Tab Group menu).
		Wed, Dec 30, 2026, at 11:15:00 AM - AI: Migrated to 26.6 so moveCurrentTabToGroup is installed for Safari 26.6.
		Thu, Jul 16, 2026, at 12:34:09 PM - Updated implementation for getGroupName and switchGroup
		Fri, Jul 10, 2026, at 10:13:33 PM - Duplicated from 26.4
*)
use textUtil : script "core/string"
use unic : script "core/unicodes"

use loggerFactory : script "core/logger-factory"

use retryLib : script "core/retry" 
use kbLib : script "core/keyboard"

property logger : missing value

property kb : missing value
property retry : missing value

property DEFAULT_GROUP_NAME : "<default>"

if {"Script Editor", "Script Debugger", "osascript"} contains the name of current application then spotCheck()

on spotCheck()
	loggerFactory's inject(me)
	logger's start()
	
	set listUtil to script "core/list"
	set cases to listUtil's splitAndTrimParagraphs("
		INFO: NOOP
		Manual: Switch to applescript-core
		Manual: Switch to Default
		Manual: Move current tab to a group
		Manual: Switch Group to Monitoring
	")
	
	set spotScript to script "core/spot-test"
	set spotClass to spotScript's new()
	set spot to spotClass's new(me, cases)
	set {caseIndex, caseDesc} to spot's start()
	if caseIndex is 0 then
		logger's finish()
		return
	end if
	
	-- activate application ""
	set sutLib to script "core/safari"
	set sut to sutLib's new()
	set sut to decorate(sut)
	
	logger's infof("Integration: Sidebar visible: {}", sut's isSidebarVisible())
	logger's infof("Is Default Group: {}", sut's isDefaultGroup())
	logger's infof("Group name before: {}", sut's getGroupName()) -- Disruptive!
	logger's infof("Integration: Is Compact: {}", sut's isCompact())
	
	-- logger's debugf("Tab groups divider index: {}", sut's _getTabGroupsDividerIndex())
	-- logger's debugf("Sidebar selected tab group index: {}", sut's _getSelectedTabGroupIndex())
	
	if caseIndex is 1 then
		
	else if caseIndex is 2 then
		sut's switchGroup("applescript-core")
		delay 1 -- Allow the group change to propagate before reading it again.		
		
	else if caseIndex is 3 then
		sut's switchGroup(missing value)
		
	else if caseIndex is 4 then
		set sutGroupName to "Unicorn"
		set sutGroupName to "Shopping"
		
		logger's debugf("sutGroupName: {}", sutGroupName)
		
		sut's moveCurrentTabToGroup(sutGroupName)
		
	else if caseIndex is 5 then
		set emoji to script "core/emoji"
		set sutGroupName to "Monitoring"
		sut's switchGroup(sutGroupName & space & emoji's EYE)
		
	else
		
	end if
	
	logger's infof("Group name after: {}", sut's getGroupName())
	
	spot's finish()
	logger's finish()
end spotCheck


(*  *)
on decorate(safariInstance)
	loggerFactory's inject(me)
	set retry to retryLib's new()
	set kb to kbLib's new()
	
	script SafariTabGroupDecorator
		property parent : safariInstance
		
		on moveCurrentTabToGroup(destinationGroupName)
			set sourceTab to getFrontTab()
			if sourceTab is missing value then return
			set theUrl to sourceTab's getURL()
			if theUrl is missing value then return

			tell application "Safari"
				set sourceWinName to name of front window
			end tell
			if sourceWinName starts with destinationGroupName then return

			if findWindowByTabGroupName(destinationGroupName) is missing value then
				logger's warnf("No Safari window found for tab group {}", destinationGroupName)
				return
			end if

			tell application "Safari"
				set destWin to first window whose name starts with destinationGroupName
				tell destWin to set current tab to (make new tab with properties {URL:theUrl})
				set miniaturized of destWin to false
			end tell
			sourceTab's closeTab()
			tell application "System Events" to tell process "Safari"
				set frontmost to true
				try
					perform action "AXRaise" of (first window whose title starts with destinationGroupName)
				end try
			end tell
		end moveCurrentTabToGroup
		
		
		(*
			Determine if on default group when:
				Sidebar Visible: first row is selected.
				Sidebar Hidden: the tab picker is small, without any labels

		*)
		on isDefaultGroup()
			set sideBarPresent to isSidebarVisible()
			logger's debugf("sideBarPresent: {}", sideBarPresent)
			
			if sideBarPresent then
				(*
				tell application "System Events" to tell process "Safari"
					-- return value of attribute "AXSelected" of row 1 of outline 1 of scroll area 1 of group 1 of splitter group 1 of front window
					return value of attribute "AXSelected" of row 1 of my _getSidebarUIOutline()

				end tell
				*)
				
				return _getSelectedTabGroupIndex() is less than _getTabGroupsDividerIndex()
			end if
			
			-- else: Sidebar not visible.
			script GroupPickerWaiter
				tell application "System Events" to tell process "Safari"
					-- first menu button of group 1 of toolbar 1 of front window whose help is "Tab Group Picker"
					-- first menu button of toolbar 1 of front window -- macOS 26.2
				end tell
				_getTabGroupPickerUI()
			end script
			set groupPicker to exec of retry on result for 40 by 0.2 -- 2 seconds max.
			if groupPicker is missing value then error "Unable to find the group picker UI"
			
			(*
			-- Old implementation, checks the size of the UI
			tell application "System Events" to tell process "Safari"
				set wh to the size of groupPicker
				(first item of wh) is less than 40
			end tell
			*)
			
			
			tell application "System Events" to tell process "Safari"
				-- set tabGroupId to get value of attribute "AXIdentifier" of menu button 1 of group 1 of toolbar 1 of front window
				set tabGroupId to get value of attribute "AXIdentifier" of my _getTabGroupPickerUI()
			end tell
			tabGroupId does not contain "TabGroup="
		end isDefaultGroup
		
		
		on getGroupName()
			set mainWindow to getFirstZoomableWindow()
			if mainWindow is missing value then return missing value
			
			tell application "System Events" to tell process "Safari"
				set windowTitle to name of mainWindow
			end tell
			
			if isDefaultGroup() then return DEFAULT_GROUP_NAME
			
			set sideBarWasVisible to isSidebarVisible()
			logger's debugf("sideBarWasVisible: {}", sideBarWasVisible)
			
			if sideBarWasVisible is false then -- let's try to simplify by getting the name from the window name
				set nameTokens to textUtil's split(windowTitle, unic's SEPARATOR)
				if number of items in nameTokens is 2 then -- There's a small risk that a current website has the same separator characters in its title and thus result in the wrong group name.
					logger's info("Returning group name from window title")
					return first item of nameTokens
					
				end if
				return DEFAULT_GROUP_NAME
				
			end if
			
			-- KILLED codes below.
			
			showSidebar()
			
			
			-- UI detects side bar is still hidden, so we wait, to make close work reliably.
			script SidebarWaiter
				if isSidebarVisible() is true then return true
			end script
			exec of retry on SidebarWaiter for 5
			
			tell application "System Events" to tell process "Safari"
				-- repeat with nextRow in rows of outline 1 of scroll area 1 of group 1 of splitter group 1 of front window
				repeat with nextRow in rows of my _getSidebarUIOutline()
					if selected of nextRow is true then
						if not sideBarWasVisible then
							-- logger's debug("Closing Sidebar...")
							my closeSidebar()
						end if
						
						set groupDesc to description of UI element 1 of UI element 1 of nextRow
						set groupNameTokens to textUtil's split(groupDesc, ",")
						return first item of groupNameTokens
					end if
				end repeat
			end tell
			
			if not sideBarWasVisible then
				closeSidebar()
			end if
			missing value
		end getGroupName
		
		
		on switchToDefaultGroup()
			switchGroup(missing value)
		end switchToDefaultGroup
		
		
		(*
			Will switch group by:
				1.  Closing the Sidebar
				2.  Triggering the group switcher menu UI
				3.  Clicking the first (missing value) or the matching menu item.
				4.  Restore if Sidebar wasn't initially closed.

			@requires app focus.
			@groupName - The group name to switch to. Missing value for default.
		*)
		on switchGroup(groupName)
			logger's debugf("switchGroup({})", groupName)
			if getGroupName() is equal to groupName then return
			
			if running of application "Safari" is false then
				logger's debug("Launching Safari...")
				activate application "Safari"
				delay 0.1
			end if
			
			tell application "System Events" to tell process "Safari"
				if (count of windows) is 0 then
					my newWindow(missing value)
				end if
			end tell
			
			set sideBarWasVisible to isSidebarVisible()
			-- logger's debugf("sideBarWasVisible: {}", sideBarWasVisible)
			
			if sideBarWasVisible then
				tell application "System Events" to tell process "Safari"
					try
						set selected of (first row of outline 1 of scroll area 1 of splitter group 1 of front window whose description of UI element 1 of UI element 1 starts with groupName) to true
					end try
				end tell
				return
				
			end if
			
			tell application "System Events" to tell process "Safari"
				set groupMenuUI to menu button 1 of group 1 of toolbar 1 of front window
				click groupMenuUI
				click menu item groupName of menu 1 of groupMenuUI
			end tell
			return
			
			-- KILLED codes below
			
			logger's debug("Closing sidebar...")
			closeSidebar()
			
			script ToolBarWaiter
				tell application "System Events" to tell process "Safari"
					set frontmost to true
					
					click my _getTabGroupPickerUI()
				end tell
				true
			end script
			set waitResult to exec of retry on result for 3
			logger's debugf("ToolBarWaiter WaitResult: {}", waitResult)
			
			tell application "System Events" to tell process "Safari"
				if groupName is missing value then
					-- The default group is the 3rd item.
					-- click menu item 3 of menu 1 of group 1 of toolbar 1 of front window
					set menuItems to menu items of my _getTabGroupMenuUI()
					set previousIsALabel to false
					repeat with nextMenuItem in menuItems
						set isLabel to not enabled of nextMenuItem
						if enabled of nextMenuItem and previousIsALabel then
							exit repeat
						end if
						set previousIsALabel to not enabled of nextMenuItem
					end repeat
					click nextMenuItem
					
				else
					try
						-- click menu item groupName of menu 1 of group 1 of toolbar 1 of window 1
						click menu item groupName of my _getTabGroupMenuUI() -- macOS 26.2
					on error the errorMessage number the errorNumber
						log errorMessage
						logger's warnf("Group: {} was not found", groupName)
						kb's pressKey("esc")
					end try
				end if
			end tell
			
			if sideBarWasVisible then showSidebar()
		end switchGroup
		
		
		on _getSelectedTabGroupIndex()
			if running of application "Safari" is false then return 0
			if not isSidebarVisible() then return 0
			set mainWindow to getFirstZoomableWindow()
			if mainWindow is missing value then return 0
			
			tell application "System Events" to tell process "Safari"
				first row of outline 1 of scroll area 1 of splitter group 1 of mainWindow whose selected is true
				(value of attribute "AXIndex" of result) + 1
			end tell
		end _getSelectedTabGroupIndex
		
		
		on _getTabGroupsDividerIndex()
			set mainWindow to getFirstZoomableWindow()
			if mainWindow is missing value then return 0
			if not isSidebarVisible() then return 0
			
			tell application "System Events" to tell process "Safari"
				first row of outline 1 of scroll area 1 of splitter group 1 of front window whose value of static text 1 of UI element 1 ends with "Tab Groups"
				(value of attribute "AXIndex" of result) + 1
			end tell
		end _getTabGroupsDividerIndex
		
		
		on _getSidebarUIOutline()
			set mainWindow to getFirstZoomableWindow()
			if mainWindow is missing value then return missing value
			
			tell application "System Events" to tell process "Safari"
				-- outline 1 of scroll area 1 of group 1 of splitter group 1 of front window
				outline 1 of scroll area 1 of splitter group 1 of mainWindow
			end tell
		end _getSidebarUIOutline
		
		
		(*
			This is the Group dropdown button when the sidebar is not visible.
		
			NOTE: This changes a lot for each macOS version update.
		*)
		on _getTabGroupPickerUI()
			set mainWindow to getFirstZoomableWindow()
			if mainWindow is missing value then return missing value
			
			tell application "System Events" to tell process "Safari"
				try
					menu button 1 of toolbar 1 of mainWindow
				on error
					menu button 1 of group 1 of toolbar 1 of mainWindow
					
				end try
			end tell
		end _getTabGroupPickerUI
		
		
		(*
			This is the menu 1 of the 	#_getTabGroupPickerUI()
		*)
		on _getTabGroupMenuUI()
			set mainWindow to getFirstZoomableWindow()
			if mainWindow is missing value then return missing value
			
			set tabGroupPickerUI to _getTabGroupPickerUI()
			
			tell application "System Events" to tell process "Safari"
				-- menu 1 of menu button 1 of menu button 1 of toolbar 1 of mainWindow
				
				-- entire contents of menu button 1 of toolbar 1 of mainWindow
				return menu 1 of tabGroupPickerUI
				-- --> {minimum value:missing value, orientation:missing value, position:{581, 168}, class:menu item, accessibility description:missing value, role description:missing value, focused:missing value, title:"Homepage", size:{258, 24}, help:missing value, entire contents:{}, enabled:true, maximum value:missing value, role:"AXMenuItem", value:missing value, subrole:missing value, selected:false, name:"Homepage", description:missing value}
			end tell
			
			"WIP"
		end _getTabGroupMenuUI
	end script
end decorate


