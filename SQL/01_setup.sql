-- Create a virtual warehouse with automatic suspension to reduce compute costs.
CREATE WAREHOUSE IF NOT EXISTS OLIST_WH
    WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE;

-- Create the database for the Olist analytics project.
CREATE DATABASE IF NOT EXISTS OLIST_ANALYTICS;

-- Create separate schemas for raw, cleaned, and analysis-ready data.
CREATE SCHEMA IF NOT EXISTS OLIST_ANALYTICS.RAW;
CREATE SCHEMA IF NOT EXISTS OLIST_ANALYTICS.STAGING;
CREATE SCHEMA IF NOT EXISTS OLIST_ANALYTICS.MART;

-- Verify that all required schemas exist.
SHOW SCHEMAS IN DATABASE OLIST_ANALYTICS;