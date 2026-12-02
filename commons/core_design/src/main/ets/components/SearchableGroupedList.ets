import {
  AppFontScaleKey,
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '../tokens/DesignTokens';
import { RowPressFeedback } from './PressableRow';

export interface GroupedSearchListItem {
  key: string;
  title: string;
  subtitle: string;
  searchText?: string;
  selected?: boolean;
  favorite?: boolean;
  disabled?: boolean;
}

export interface GroupedSearchListGroup {
  key: string;
  title: string;
  items: GroupedSearchListItem[];
  initiallyExpanded?: boolean;
}

interface SearchableGroupedRow {
  rowKey: string;
  kind: 'header' | 'item';
  groupKey: string;
  groupTitle: string;
  itemCount: number;
  expanded: boolean;
  item?: GroupedSearchListItem;
}

const TRANSPARENT_FILL: string = '#00000000';

const EMPTY_GROUPED_SEARCH_ITEM: GroupedSearchListItem = {
  key: '',
  title: '',
  subtitle: ''
};

function matchesGroupedSearchItem(item: GroupedSearchListItem, query: string): boolean {
  const normalized: string = query.trim().toLowerCase();
  if (normalized.length === 0) {
    return true;
  }
  const haystack: string = `${item.title}\n${item.subtitle}\n${item.searchText ?? ''}`.toLowerCase();
  return haystack.indexOf(normalized) >= 0;
}

function isGroupedSearchGroupExpanded(
  group: GroupedSearchListGroup,
  query: string,
  manuallyExpandedKeys: string[],
  manuallyCollapsedKeys: string[]
): boolean {
  if (query.trim().length > 0) {
    return true;
  }
  if (manuallyExpandedKeys.indexOf(group.key) >= 0) {
    return true;
  }
  if (manuallyCollapsedKeys.indexOf(group.key) >= 0) {
    return false;
  }
  return group.initiallyExpanded !== false;
}

@ComponentV2
struct SearchableGroupHeaderRow {
  @Param title: string = '';
  @Param itemCount: number = 0;
  @Param expanded: boolean = true;
  @Param interactive: boolean = true;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onToggle: () => void = (): void => {};

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.XXS }) {
      SymbolGlyph(this.expanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
        .fontSize(12)
        .fontColor([this.palette().textTertiary])
        .width(20)
      Text(this.title)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
        .lineHeight(scaleLineHeight(17, this.fontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(`${this.itemCount}`)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.fontScale))
        .fontColor(this.palette().textTertiary)
    }
    .width('100%')
    .constraintSize({ minHeight: KimiRowHeight.REGULAR })
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM })
    .borderRadius(KimiRadiusScale.MEDIUM)
    .alignItems(VerticalAlign.Center)
    .attributeModifier(new RowPressFeedback(this.isDark, TRANSPARENT_FILL))
    .accessibilityText(`${this.title}，${this.expanded ? '收起' : '展开'}`)
    .onClick((): void => {
      if (this.interactive) {
        this.onToggle();
      }
    })
  }
}

@ComponentV2
struct SearchableGroupItemRow {
  @Param item: GroupedSearchListItem = EMPTY_GROUPED_SEARCH_ITEM;
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param selected: boolean = false;
  @Param favorite: boolean = false;
  @Param disabled: boolean = false;
  @Param showFavorite: boolean = false;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param onSelect: (item: GroupedSearchListItem) => void = (_item: GroupedSearchListItem): void => {};
  @Param onFavorite?: (item: GroupedSearchListItem) => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(scaleFontSize(KimiTypography.BODY, this.fontScale))
            .lineHeight(scaleLineHeight(20, this.fontScale))
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
              .lineHeight(scaleLineHeight(17, this.fontScale))
              .fontColor(this.palette().textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.selected) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(15)
            .fontColor([this.palette().accentBlue])
        }
      }
      .layoutWeight(1)
      .constraintSize({ minHeight: 52 })
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
      .borderRadius(KimiRadiusScale.MEDIUM)
      .alignItems(VerticalAlign.Center)
      .enabled(!this.disabled)
      .opacity(this.disabled ? 0.38 : 1)
      .attributeModifier(new RowPressFeedback(
        this.isDark,
        this.selected ? this.palette().selectionFill : TRANSPARENT_FILL
      ))
      .accessibilityText(this.title)
      .onClick((): void => {
        if (!this.disabled) {
          this.onSelect(this.item);
        }
      })

      if (this.showFavorite && this.onFavorite !== undefined) {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph(this.favorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
            .fontSize(16)
            .fontColor([this.favorite ? this.palette().accentBlue : this.palette().textTertiary])
        }
        .backgroundColor(TRANSPARENT_FILL)
        .constraintSize({ minWidth: KimiRowHeight.REGULAR, minHeight: KimiRowHeight.REGULAR })
        .accessibilityText(this.favorite ? `取消收藏 ${this.title}` : `收藏 ${this.title}`)
        .hitTestBehavior(HitTestMode.Block)
        .onClick((): void => {
          this.onFavorite?.(this.item);
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct SearchableGroupedList {
  @Param groups: GroupedSearchListGroup[] = [];
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param searchPlaceholder: string = '搜索';
  @Param emptyText: string = '没有匹配的内容';
  @Param showFavorites: boolean = false;
  @Param onSelect: (item: GroupedSearchListItem) => void = (_item: GroupedSearchListItem): void => {};
  @Param onFavorite?: (item: GroupedSearchListItem) => void = undefined;
  @Local private query: string = '';
  @Local private manuallyExpandedKeys: string[] = [];
  @Local private manuallyCollapsedKeys: string[] = [];
  @Local private visibleRows: SearchableGroupedRow[] = [];

  aboutToAppear(): void {
    this.rebuildVisibleRows();
  }

  @Monitor('groups')
  private onGroupsChanged(): void {
    this.rebuildVisibleRows();
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private toggleGroupByKey(groupKey: string, currentlyExpanded: boolean): void {
    if (this.query.trim().length > 0) {
      return;
    }
    if (currentlyExpanded) {
      this.manuallyExpandedKeys = this.manuallyExpandedKeys.filter((key: string): boolean => key !== groupKey);
      if (this.manuallyCollapsedKeys.indexOf(groupKey) < 0) {
        this.manuallyCollapsedKeys = this.manuallyCollapsedKeys.concat([groupKey]);
      }
    } else {
      this.manuallyCollapsedKeys = this.manuallyCollapsedKeys.filter((key: string): boolean => key !== groupKey);
      if (this.manuallyExpandedKeys.indexOf(groupKey) < 0) {
        this.manuallyExpandedKeys = this.manuallyExpandedKeys.concat([groupKey]);
      }
    }
    this.rebuildVisibleRows();
  }

  private rebuildVisibleRows(): void {
    const rows: SearchableGroupedRow[] = [];
    for (let i: number = 0; i < this.groups.length; i++) {
      const group: GroupedSearchListGroup = this.groups[i];
      const matchedItems: GroupedSearchListItem[] = group.items.filter(
        (item: GroupedSearchListItem): boolean => matchesGroupedSearchItem(item, this.query)
      );
      if (matchedItems.length === 0) {
        continue;
      }
      const expanded: boolean = isGroupedSearchGroupExpanded(
        group,
        this.query,
        this.manuallyExpandedKeys,
        this.manuallyCollapsedKeys
      );
      rows.push({
        rowKey: `header:${group.key}`,
        kind: 'header',
        groupKey: group.key,
        groupTitle: group.title,
        itemCount: matchedItems.length,
        expanded: expanded
      });
      if (expanded) {
        for (let j: number = 0; j < matchedItems.length; j++) {
          const item: GroupedSearchListItem = matchedItems[j];
          rows.push({
            rowKey: `item:${group.key}:${item.key}`,
            kind: 'item',
            groupKey: group.key,
            groupTitle: group.title,
            itemCount: matchedItems.length,
            expanded: expanded,
            item: item
          });
        }
      }
    }
    this.visibleRows = rows;
  }

  build() {
    Column({ space: KimiSpacing.SM }) {
      Row({ space: KimiSpacing.XXS }) {
        TextInput({ text: this.query, placeholder: this.searchPlaceholder })
          .fontSize(scaleFontSize(KimiTypography.BODY, this.fontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .backgroundColor(TRANSPARENT_FILL)
          .layoutWeight(1)
          .constraintSize({ minHeight: KimiRowHeight.REGULAR })
          .padding({ left: KimiSpacing.MD, right: this.query.length > 0 ? KimiSpacing.XXS : KimiSpacing.MD })
          .onChange((value: string): void => {
            this.query = value;
            this.rebuildVisibleRows();
          })

        if (this.query.length > 0) {
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([this.palette().textTertiary])
          }
          .backgroundColor(TRANSPARENT_FILL)
          .constraintSize({ minWidth: KimiRowHeight.REGULAR, minHeight: KimiRowHeight.REGULAR })
          .accessibilityText('清空搜索')
          .onClick((): void => {
            this.query = '';
            this.rebuildVisibleRows();
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: KimiRowHeight.REGULAR })
      .backgroundColor(this.palette().surfaceSubtle)
      .borderRadius(KimiRadiusScale.MEDIUM)
      .alignItems(VerticalAlign.Center)

      if (this.visibleRows.length === 0) {
        Column() {
          Text(this.emptyText)
            .fontSize(scaleFontSize(KimiTypography.BODY, this.fontScale))
            .lineHeight(scaleLineHeight(21, this.fontScale))
            .fontColor(this.palette().textSecondary)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding(KimiSpacing.XL)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Start)
      } else {
        List({ space: KimiSpacing.XXS }) {
          Repeat<SearchableGroupedRow>(this.visibleRows)
            .each((entry: RepeatItem<SearchableGroupedRow>) => {
              ListItem() {
                if (entry.item.kind === 'header') {
                  SearchableGroupHeaderRow({
                    title: entry.item.groupTitle,
                    itemCount: entry.item.itemCount,
                    expanded: entry.item.expanded,
                    interactive: this.query.trim().length === 0,
                    isDark: this.isDark,
                    fontScale: this.fontScale,
                    onToggle: (): void => {
                      this.toggleGroupByKey(entry.item.groupKey, entry.item.expanded);
                    }
                  })
                } else if (entry.item.item !== undefined) {
                  SearchableGroupItemRow({
                    item: entry.item.item,
                    title: entry.item.item.title,
                    subtitle: entry.item.item.subtitle,
                    selected: entry.item.item.selected === true,
                    favorite: entry.item.item.favorite === true,
                    disabled: entry.item.item.disabled === true,
                    showFavorite: this.showFavorites,
                    isDark: this.isDark,
                    fontScale: this.fontScale,
                    onSelect: (selectedItem: GroupedSearchListItem): void => {
                      this.onSelect(selectedItem);
                    },
                    onFavorite: this.onFavorite
                  })
                }
              }
            })
            .key((row: SearchableGroupedRow): string => row.rowKey)
            .virtualScroll({ totalCount: this.visibleRows.length })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.SM })
  }
}
