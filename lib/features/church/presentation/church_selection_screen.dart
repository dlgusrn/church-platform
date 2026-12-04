import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../data/church_repository.dart';
import 'church_profile_screen.dart';
import 'church_ui_components.dart';

class ChurchSelectionScreen extends StatefulWidget {
  const ChurchSelectionScreen({super.key});

  @override
  State<ChurchSelectionScreen> createState() => _ChurchSelectionScreenState();
}

class _ChurchSelectionScreenState extends State<ChurchSelectionScreen> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final user = state.currentUser;
    if (user == null) return const SizedBox.shrink();
    final repo = state.churchRepository;
    final directory = user.isPlatformAdmin && repo is ManagedChurchRepository
        ? repo
        : null;
    final all = user.approvedMemberships;
    final active = state.activeMembership;
    final query = search.text.trim().toLowerCase();
    final matches = all
        .where((m) => m.church.name.toLowerCase().contains(query))
        .toList();

    Future<void> refresh() async {
      try {
        await state.refreshChurchSelection();
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('교회 목록을 불러오지 못했습니다. 다시 시도해 주세요.')),
          );
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        leading: active == null
            ? null
            : IconButton(
                tooltip: '이전 화면',
                onPressed: state.cancelChurchSelection,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
        title: Text(directory == null ? '소속 교회 선택' : '전체 교회 관리 및 변경'),
        actions: [
          IconButton(
            tooltip: '목록 새로고침',
            onPressed: refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                directory == null
                    ? '${user.name}님, 이용할 교회를 선택해주세요.'
                    : '교회를 누르면 전환됩니다. 정보 버튼으로 교회를 변경하지 않고 수정할 수 있습니다.',
              ),
              const SizedBox(height: 16),
              if (directory != null && all.isNotEmpty) ...[
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('새 교회 등록'),
                  onPressed: () async {
                    final saved = await editChurchProfile(
                      context,
                      directory,
                      (active ?? all.first).church.id,
                      state.refreshChurchSelection,
                    );
                    if (mounted && saved) setState(search.clear);
                  },
                ),
                const SizedBox(height: 16),
              ],
              if (directory != null || all.length > 2 || query.isNotEmpty)
                TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: '교회명 검색',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '검색 지우기',
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(search.clear),
                          ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                query.isEmpty
                    ? '전체 ${all.length}곳'
                    : '검색 결과 ${matches.length}곳',
              ),
              const SizedBox(height: 12),
              if (matches.isEmpty) const Text('표시할 교회가 없습니다.'),
              for (final m in matches)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ChurchCard(
                    name: m.church.name,
                    subtitle: active?.id == m.id
                        ? '현재 선택 · ${m.roleName}'
                        : m.roleName,
                    selected: active?.id == m.id,
                    onTap: () => state.activateChurch(m),
                    trailing: directory == null
                        ? null
                        : TextButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ChurchProfileScreen(
                                  churchId: m.church.id,
                                  repository: directory,
                                  onSaved: state.refreshChurchSelection,
                                ),
                              ),
                            ),
                            child: const Text('정보'),
                          ),
                  ),
                ),
              if (state.membershipError != null) Text(state.membershipError!),
              TextButton.icon(
                onPressed: state.signOut,
                icon: const Icon(Icons.logout_rounded),
                label: const Text('다른 계정으로 로그인'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
