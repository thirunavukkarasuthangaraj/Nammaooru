import { NgModule } from '@angular/core';
import { RouterModule, Routes } from '@angular/router';
import { ShopOwnerDashboardComponent } from './components/shop-owner-dashboard/shop-owner-dashboard.component';
import { ShopProfileComponent } from './components/shop-profile/shop-profile.component';
import { ShopOverviewComponent } from './components/shop-overview/shop-overview.component';
import { MyProductsComponent } from './components/my-products/my-products.component';
import { InventoryManagementComponent } from './components/inventory-management/inventory-management.component';
import { OrderManagementComponent } from './components/order-management/order-management.component';
import { OrdersManagementComponent } from './components/orders-management/orders-management.component';
import { DeliveryManagementComponent } from './components/delivery-management/delivery-management.component';
import { AddProductComponent } from './components/add-product/add-product.component';
import { BulkUploadComponent } from './components/bulk-upload/bulk-upload.component';
import { CategoriesComponent } from './components/categories/categories.component';
import { CategoryProductsComponent } from './components/category-products/category-products.component';
import { CustomerManagementComponent } from './components/customer-management/customer-management.component';
import { ShopSettingsComponent } from './components/shop-settings/shop-settings.component';
import { NotificationsComponent } from './components/notifications/notifications.component';
import { ProductsPricingComponent } from './components/products-pricing/products-pricing.component';
import { BusinessSummaryComponent } from './components/business-summary/business-summary.component';
import { BusinessHoursComponent } from './components/business-hours/business-hours.component';
import { DeliveryHoursComponent } from './components/delivery-hours/delivery-hours.component';
import { FoodMenuComponent } from './components/food-menu/food-menu.component';
import { BrowseProductsComponent } from './components/browse-products/browse-products.component';
import { ComboListComponent } from './components/combo-management/combo-list.component';
import { ShopPromoListComponent } from './components/promo-codes/shop-promo-list.component';
import { PosBillingComponent } from './components/pos-billing/pos-billing.component';
import { BulkEditComponent } from './components/bulk-edit/bulk-edit.component';
import { BillSettingsComponent } from './components/bill-settings/bill-settings.component';
import { PaymentsComponent } from './components/payments/payments.component';
import { DailyUpdatesComponent } from './components/daily-updates/daily-updates.component';

const routes: Routes = [
  {
    path: 'payments',
    component: PaymentsComponent
  },
  {
    path: '',
    redirectTo: 'dashboard',
    pathMatch: 'full'
  },
  {
    path: 'summary',
    component: BusinessSummaryComponent
  },
  {
    path: 'profile',
    component: ShopProfileComponent
  },
  {
    path: 'products-pricing',
    component: ProductsPricingComponent
  },
  {
    path: 'orders',
    redirectTo: 'orders-management',
    pathMatch: 'full'
  },
  {
    path: 'orders-management',
    component: OrdersManagementComponent
  },
  {
    path: 'whatsapp-inbox',
    loadComponent: () => import('../admin/components/whatsapp-inbox/whatsapp-inbox.component')
      .then(m => m.WhatsAppInboxComponent)
  },
  {
    path: 'delivery-management',
    component: DeliveryManagementComponent
  },
  {
    path: 'dashboard',
    component: ShopOwnerDashboardComponent
  },
  {
    path: 'overview',
    component: ShopOverviewComponent
  },
  {
    path: 'my-products',
    component: MyProductsComponent
  },
  {
    path: 'my-products/add',
    component: AddProductComponent
  },
  {
    path: 'my-products/edit/:id',
    component: AddProductComponent
  },
  {
    path: 'my-products/bulk-upload',
    component: BulkUploadComponent
  },
  {
    path: 'my-products/categories',
    component: CategoriesComponent
  },
  {
    path: 'browse-products',
    component: BrowseProductsComponent
  },
  {
    path: 'combos',
    component: ComboListComponent
  },
  {
    path: 'promo-codes',
    component: ShopPromoListComponent
  },
  {
    path: 'pos-billing',
    component: PosBillingComponent
  },
  {
    path: 'bill-settings',
    component: BillSettingsComponent
  },
  {
    path: 'bulk-edit',
    component: BulkEditComponent
  },
  {
    path: 'daily-updates',
    component: DailyUpdatesComponent
  },
  {
    path: 'inventory',
    component: InventoryManagementComponent
  },
  {
    path: 'shop/profile',
    component: ShopProfileComponent
  },
  {
    path: 'customers',
    component: CustomerManagementComponent
  },
  {
    path: 'settings',
    component: ShopSettingsComponent
  },
  {
    path: 'business-hours',
    component: BusinessHoursComponent
  },
  {
    // When the shop DELIVERS, which can be narrower than when it is open. These hours
    // generate the delivery windows customers can book.
    path: 'delivery-hours',
    component: DeliveryHoursComponent
  },
  {
    // Bulk food ordering: packs, function menus, head-count discount and the
    // food orders customers have placed.
    path: 'food-menu',
    component: FoodMenuComponent
  },
  {
    path: 'notifications',
    component: NotificationsComponent
  },
  // Analytics route
  {
    path: 'analytics',
    component: BusinessSummaryComponent // Reuse for now
  },
  // Categories route
  {
    path: 'categories',
    component: CategoriesComponent
  },
  {
    path: 'category-products',
    component: CategoryProductsComponent
  },
  // Order routes
  {
    path: 'orders/today',
    component: OrderManagementComponent // Will filter for today
  },
  {
    path: 'orders/history',
    component: OrderManagementComponent // Will show all orders
  },
  // Customer routes
  {
    path: 'reviews',
    component: CustomerManagementComponent // Placeholder
  },
  {
    path: 'loyalty',
    component: CustomerManagementComponent // Placeholder
  },
  // Finance routes
  {
    path: 'revenue',
    component: BusinessSummaryComponent // Shows revenue data
  },
  {
    path: 'payouts',
    component: BusinessSummaryComponent // Placeholder
  },
  {
    path: 'reports',
    component: BusinessSummaryComponent // Placeholder
  },
  {
    path: 'products',
    loadChildren: () => import('../product/product.module').then(m => m.ProductModule)
  },
  {
    path: 'shop',
    loadChildren: () => import('../shop/shop.module').then(m => m.ShopModule)
  }
];

@NgModule({
  imports: [RouterModule.forChild(routes)],
  exports: [RouterModule]
})
export class ShopOwnerRoutingModule { }
