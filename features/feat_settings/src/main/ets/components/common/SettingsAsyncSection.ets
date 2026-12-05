import { StatusPlaceholderCard } from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { SettingsLoadState } from '../../models/SettingsLoadSupport';
import { SettingsGroupedCard } from './SettingsNativeRows';
import { SettingsSkeletonRows, SettingsStateNotice } from './SettingsLoadStates';

@ComponentV2
export struct SettingsAsyncSection {
  @Param state: SettingsLoadState = 'loading';
  @Param isEmpty: boolean = false;
  @Param isDark: boolean = false;
  @Param isModalMode: boolean = false;
  @Param wrapInCard: boolean = false;
  @Param useStatusCardOnFail: boolean = false;
  @Param fillHeight: boolean = false;
  @Param skeletonRows: number = 3;
  @Param loadingHint: string = '正在加载…';
  @Param failedTitle: string = '加载失败';
  @Param failedHint: string = '';
  @Param emptyTitle: string = '';
  @Param emptyHint: string = '';
  @Param onRetry?: () => void = undefined;
  @BuilderParam ready: () => void;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Builder
  private renderSkeleton(): void {
    SettingsSkeletonRows({
      rowCount: this.skeletonRows,
      isDark: this.isDark,
      hint: this.loadingHint
    })
  }

  @Builder
  private renderFailed(): void {
    SettingsStateNotice({
      state: 'failed',
      isDark: this.isDark,
      failedTitle: this.failedTitle,
      failedHint: this.failedHint,
      onRetry: this.onRetry
    })
  }

  @Builder
  private renderEmpty(): void {
    SettingsStateNotice({
      state: 'empty',
      isDark: this.isDark,
      emptyTitle: this.emptyTitle,
      emptyHint: this.emptyHint
    })
  }

  build() {
    if (this.state === 'loading') {
      if (this.wrapInCard) {
        SettingsGroupedCard({ isDark: this.isDark, isModalMode: this.isModalMode }) {
          this.renderSkeleton()
        }
      } else {
        this.renderSkeleton()
      }
    } else if (this.state === 'failed') {
      if (this.useStatusCardOnFail) {
        StatusPlaceholderCard({
          tone: 'error',
          title: this.failedTitle,
          description: this.failedHint,
          actionLabel: '重试',
          isDark: this.isDark,
          fontScale: this.prefs.appFontScale,
          onAction: this.onRetry
        })
      } else if (this.wrapInCard) {
        SettingsGroupedCard({ isDark: this.isDark, isModalMode: this.isModalMode }) {
          this.renderFailed()
        }
      } else {
        this.renderFailed()
      }
    } else if ((this.state === 'empty' || this.isEmpty) && this.emptyTitle.length > 0) {
      if (this.wrapInCard) {
        SettingsGroupedCard({ isDark: this.isDark, isModalMode: this.isModalMode }) {
          this.renderEmpty()
        }
      } else {
        this.renderEmpty()
      }
    } else if (this.fillHeight) {
      Column() {
        this.ready()
      }
      .width('100%')
      .height('100%')
    } else {
      this.ready()
    }
  }
}
