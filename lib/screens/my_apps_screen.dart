// What is this file for?
// "My apps": the full on-device inventory with search (Hindi-aware, via
// the inventory search), category chips, sorting, counts, tap to open,
// long-press for facts, and teaching a short spoken name. One column on
// phones, a two-column grid on tablets.

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_categories.dart';
import '../core/app_theme.dart';
import '../models/installed_app.dart';
import '../services/agent_loop_service.dart';
import '../services/app_capability_service.dart';
import '../services/app_inventory_service.dart';
import '../services/recipe_service.dart';
import '../widgets/app_button.dart';
import '../widgets/app_card.dart';
import '../widgets/app_dropdown.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/app_text.dart';
import '../widgets/app_text_field.dart';
import '../widgets/app_list_tile.dart';
import 'app_capabilities_screen.dart';
import '../widgets/section_title.dart';

/// Full searchable list of the phone's launchable apps.
class MyAppsScreen extends StatefulWidget {
  const MyAppsScreen({
    super.key,
    required this.inventory,
    this.capabilities,
    this.agent,
    this.recipes,
  });

  /// The inventory backing this screen.
  final AppInventoryService inventory;

  /// Capability scanner for the per-app capabilities screen.
  final AppCapabilityService? capabilities;

  /// Agent service for learned-skill replay (optional).
  final AgentLoopService? agent;

  /// Learned recipes (optional).
  final RecipeService? recipes;

  @override
  State<MyAppsScreen> createState() => _MyAppsScreenState();
}

class _MyAppsScreenState extends State<MyAppsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _aliasWordController = TextEditingController();
  final TextEditingController _aliasAppController = TextEditingController();
  String _category = 'all';
  String _sort = 'name';
  List<InstalledApp>? _searchMatches;
  int _searchSequence = 0;

  @override
  void dispose() {
    _searchController.dispose();
    _aliasWordController.dispose();
    _aliasAppController.dispose();
    super.dispose();
  }

  /// Runs the Hindi-aware inventory search as the user types.
  Future<void> _onSearchChanged(String text) async {
    final sequence = ++_searchSequence;
    final query = text.trim();
    if (query.isEmpty) {
      if (mounted) setState(() => _searchMatches = null);
      return;
    }
    final matches = await widget.inventory.findAppsByName(query);
    if (!mounted || sequence != _searchSequence) return;
    setState(() {
      _searchMatches = matches.map((match) => match.app).toList();
    });
  }

  /// Saves one taught short name for the typed app.
  Future<void> _saveAlias() async {
    final alias = _aliasWordController.text.trim();
    final appName = _aliasAppController.text.trim();
    if (alias.isEmpty || appName.isEmpty) return;
    await widget.inventory.ensureApps();
    final matches = await widget.inventory.findAppsByName(appName);
    if (!mounted) return;
    if (matches.isEmpty || matches.first.score < appConfidentScore) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('I could not find an app called $appName.')),
      );
      return;
    }
    final app = matches.first.app;
    await widget.inventory.addUserAlias(alias, app.packageName);
    if (!mounted) return;
    _aliasWordController.clear();
    _aliasAppController.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('I will call ${app.label} "$alias" now.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'My apps',
      body: ListenableBuilder(
        listenable: widget.inventory,
        builder: (context, child) {
          final filtered = _visibleApps();
          return Padding(
            padding: const EdgeInsets.all(AppSpacing.medium),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTextField(
                  controller: _searchController,
                  hintText: 'Search apps…',
                  onChanged: (value) => unawaited(_onSearchChanged(value)),
                ),
                const SizedBox(height: AppSpacing.small),
                _buildCategoryChips(),
                const SizedBox(height: AppSpacing.small),
                _buildSortAndStatus(),
                const SizedBox(height: AppSpacing.small),
                Expanded(child: _buildAppsList(filtered)),
                const SizedBox(height: AppSpacing.small),
                _buildAliasSection(),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Apps after category, sort and search are applied.
  List<InstalledApp> _visibleApps() {
    final searched = _searchMatches;
    if (searched != null) {
      if (_category == 'all') return searched;
      return searched.where((app) => app.categoryKey == _category).toList();
    }
    return widget.inventory.sortedApps(
      widget.inventory.apps,
      category: _category == 'all' ? null : _category,
      sort: _sort,
    );
  }

  Widget _buildCategoryChips() {
    final options = <String>['all', ...appCategoryKeys];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final key in options) ...[
            ChoiceChip(
              label: Text(key == 'all' ? 'All' : appCategoryLabel(key)),
              selected: _category == key,
              onSelected: (_) => setState(() => _category = key),
            ),
            const SizedBox(width: AppSpacing.extraSmall),
          ],
        ],
      ),
    );
  }

  Widget _buildSortAndStatus() {
    final updated = widget.inventory.updatedAt;
    final timeText = updated == null
        ? 'Not read yet'
        : 'Updated '
              '${updated.hour.toString().padLeft(2, '0')}:'
              '${updated.minute.toString().padLeft(2, '0')}';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: AppDropdown<String>(
            label: 'Sort',
            value: _sort,
            items: const ['name', 'recent', 'oldest'],
            onChanged: (value) => setState(() => _sort = value),
          ),
        ),
        const SizedBox(width: AppSpacing.medium),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: widget.inventory.isReadingApps,
                builder: (context, reading, child) => AppText(
                  reading
                      ? 'Reading your apps...'
                      : '${widget.inventory.count} apps • $timeText',
                  role: AppTextRole.caption,
                  useMutedColor: true,
                ),
              ),
              const SizedBox(height: AppSpacing.extraSmall),
              AppButton(
                label: 'Refresh',
                icon: Icons.refresh_rounded,
                expand: false,
                onPressed: () =>
                    unawaited(widget.inventory.scanInstalledApps()),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAppsList(List<InstalledApp> apps) {
    if (apps.isEmpty) {
      return const Center(
        child: AppText(
          'No apps found. Try another search or category.',
          role: AppTextRole.body,
          textAlign: TextAlign.center,
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 700;
        if (isTablet) {
          return GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisExtent: 84,
              crossAxisSpacing: 8,
              mainAxisSpacing: 4,
            ),
            itemCount: apps.length,
            itemBuilder: (context, index) => _tileFor(apps[index]),
          );
        }
        return ListView.builder(
          itemCount: apps.length,
          itemBuilder: (context, index) => _tileFor(apps[index]),
        );
      },
    );
  }

  Widget _tileFor(InstalledApp app) {
    return AppListTile(
      app: app,
      inventory: widget.inventory,
      onTap: () => unawaited(openInstalledApp(context, widget.inventory, app)),
      onLongPress: () => unawaited(
        showInstalledAppInfo(
          context,
          app,
          onShowCapabilities: widget.capabilities == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => AppCapabilitiesScreen(
                      app: app,
                      inventory: widget.inventory,
                      capabilities: widget.capabilities!,
                      agent: widget.agent,
                      recipes: widget.recipes,
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildAliasSection() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle(title: 'Short names'),
          const SizedBox(height: AppSpacing.extraSmall),
          const AppText(
            'Teach Jinn a short name, like calling Instagram "insta".',
            role: AppTextRole.caption,
            useMutedColor: true,
          ),
          const SizedBox(height: AppSpacing.small),
          AppTextField(
            controller: _aliasAppController,
            hintText: 'App name, e.g. Instagram',
          ),
          const SizedBox(height: AppSpacing.small),
          AppTextField(
            controller: _aliasWordController,
            hintText: 'Short name, e.g. insta',
          ),
          const SizedBox(height: AppSpacing.small),
          AppButton(
            label: 'Remember this name',
            icon: Icons.bookmark_add_outlined,
            onPressed: _saveAlias,
          ),
        ],
      ),
    );
  }
}
